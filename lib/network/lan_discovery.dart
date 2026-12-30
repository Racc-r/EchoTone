import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../core/bug_report.dart';
import '../core/device_info.dart';
import '../core/wifi_multicast_controller.dart';
import 'connection_offer.dart';
import 'lan_addresses.dart';
import 'lan_endpoint.dart';
import 'lan_network_monitor.dart';

/// 局域网发现与 TCP 服务端点。
///
/// 被控端：绑定配对 TCP 端口，并周期性通过 UDP 广播本机端点；
/// 主控端：监听 UDP 广播收集对端端点，验证码匹配后通过 TCP Socket 连接被控端。
class LanDiscovery with WidgetsBindingObserver {
  static const int defaultServicePort = 47821;
  static const int discoveryPort = 47822;
  static const String discoveryMulticastGroup = '239.255.47.22';
  static const String announcementMessageType = 'echotone_lan_announce';
  static const String queryMessageType = 'echotone_lan_discovery_query';

  ServerSocket? _hostServer;
  RawDatagramSocket? _udp;
  StreamSubscription<RawSocketEvent>? _udpSubscription;
  Timer? _queryTimer;
  List<InternetAddress>? _cachedTargets;
  final Set<String> _hosts = <String>{};
  String? _deviceId;
  Timer? _broadcastTimer;
  Timer? _rebindTimer;
  LanNetworkMonitor? _monitor;
  LanEndpoint? _advertised;
  int _retryAttempts = 0;
  Future<LanEndpoint>? _startFuture;
  final StreamController<LanEndpoint> _foundController =
      StreamController<LanEndpoint>.broadcast();
  Future<bool> Function(Socket socket, LanEndpoint endpoint)? confirmIncoming;
  void Function(LanEndpoint endpoint)? onPeerClosed;
  IncomingConnectionGate? _gate;
  final WifiMulticastController _multicastLock = WifiMulticastController.instance;
  bool _wantDiscovery = false;
  bool _closingUdp = false;
  Future<void>? _resuming;
  String? _discoveryErrorText;
  String? _lastSendError;
  DateTime? _lastSendErrorAt;
  int _receivedCount = 0;
  int _sentCount = 0;
  final Map<String, DateTime> _lastSeenLog = <String, DateTime>{};

  LanDiscovery() {
    WidgetsBinding.instance.addObserver(this);
  }

  Stream<LanEndpoint> get found => _foundController.stream;

  bool get isDiscovering => _udp != null;

  List<String> get localAddresses => List<String>.unmodifiable(_hosts);

  String? get discoveryError => _discoveryErrorText;

  int get receivedBroadcastCount => _receivedCount;

  int get sentBroadcastCount => _sentCount;

  /// 主控端发起连接前登记本机主动连接，供被控端判断是否属于双方同时互连。
  void markOutgoingAttempt(LanEndpoint endpoint) {
    _gate?.markOutgoingAttempt(
      endpoint.host,
      endpoint.deviceId,
    );
  }

  void clearOutgoingAttempt() {
    _gate?.clearOutgoingAttempt();
  }

  /// 被控端启动 TCP 监听并开始 UDP 端点广播。
  Future<LanEndpoint> startHost({
    required String pairingCode,
    String? nickname,
    int port = defaultServicePort,
  }) {
    final ongoing = _startFuture;
    if (ongoing != null) return ongoing;

    final future = _startHostInternal(
      pairingCode: pairingCode,
      nickname: nickname,
      port: port,
    );
    _startFuture = future;
    future.then(
      (_) => _startFuture = null,
      onError: (_) => _startFuture = null,
    );
    return future;
  }

  Future<LanEndpoint> _startHostInternal({
    required String pairingCode,
    String? nickname,
    int port = defaultServicePort,
  }) async {
    // 重新生成验证码或异常重试时，旧监听可能仍在；先释放旧 TCP Server，
    // 避免同一进程重复 bind 47821 触发 shared flag 错误。
    await _closeHostListener();
    _hostServer = await ServerSocket.bind(InternetAddress.anyIPv4, port);
    final localInterfaces = await LanAddressUtils.localInterfaces();
    final localAddresses =
        localInterfaces.map((item) => item.address).toList(growable: false);
    final localIp = LanAddressUtils.preferredAddress(localInterfaces);
    _hosts
      ..clear()
      ..addAll(localAddresses);
    final identity = await DeviceInfoController.instance.getIdentity();
    _deviceId = identity.deviceId;
    final endpoint = LanEndpoint(
      host: localIp ?? '0.0.0.0',
      hosts: localAddresses,
      port: _hostServer!.port,
      pairingCode: pairingCode,
      model: identity.model,
      nickname: nickname?.trim(),
      deviceId: identity.deviceId,
      androidId: identity.androidId,
      imei: identity.imei,
      isLocal: true,
    );
    _advertised = endpoint;
    _monitor?.stop();
    _monitor = LanNetworkMonitor(_handleLocalAddressesChanged);
    unawaited(_monitor!.start());
    _gate = IncomingConnectionGate(
      localDeviceId: identity.deviceId,
      localHost: localIp,
    );
    _hostServer!.listen((socket) async {
      final remote = LanEndpoint(
        host: socket.remoteAddress.address,
        port: socket.remotePort,
        pairingCode: pairingCode,
      );
      BugReportController.instance.log(
        '局域网 TCP 接入：${remote.host}:${remote.port}',
      );
      final gate = _gate;
      final offer = gate?.evaluate(remoteHost: remote.host) ??
          ConnectionOfferDecision.accept();
      if (!offer.accept) {
        BugReportController.instance.log(
          '局域网 TCP 接入被拒绝：${remote.host}:${remote.port}，原因：${offer.reason}',
        );
        await ConnectionRejection.rejectSocket(socket, offer.reason);
        return;
      }

      bool allowed;
      try {
        allowed = await confirmIncoming?.call(socket, remote) ?? true;
      } catch (_) {
        allowed = false;
      }
      if (!allowed) {
        BugReportController.instance.log(
          '局域网 TCP 接入被用户拒绝：${remote.host}:${remote.port}',
        );
        gate?.markDeclined(remote.host, remote.deviceId);
        await ConnectionRejection.rejectSocket(
          socket,
          ConnectionOfferReasons.userDenied,
        );
        return;
      }
      BugReportController.instance.log(
        '局域网 TCP 接入已允许：${remote.host}:${remote.port}',
      );
      gate?.markAccepted(remote.host, remote.deviceId);
      var closed = false;
      void notifyClosed() {
        if (closed) return;
        closed = true;
        gate?.markClosed(
          remoteHost: remote.host,
          remoteDeviceId: remote.deviceId,
        );
        onPeerClosed?.call(remote);
      }

      // Socket 的数据监听由确认后的 ControlSession 持有；这里只等待关闭，
      // 不能再次 listen，否则同一 Socket 会触发 “Stream has already been listened to”。
      unawaited(
        socket.done
            .then((_) => notifyClosed())
            .catchError((_) => notifyClosed()),
      );
      _foundController.add(remote);
    });
    await _startAdvertiser(endpoint);
    return endpoint;
  }

  Future<void> _closeHostListener() async {
    _broadcastTimer?.cancel();
    _broadcastTimer = null;
    _gate?.reset();
    _gate = null;
    final server = _hostServer;
    _hostServer = null;
    await server?.close();
  }

  /// 主控端启动 UDP 端点监听。
  Future<void> startDiscovery({bool rebind = false}) async {
    _wantDiscovery = true;
    if (rebind) {
      await _closeDatagram();
    }
    if (_udp != null) return;
    _rebindTimer?.cancel();
    _rebindTimer = null;
    try {
      _udp = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
      );
    } catch (error) {
      _udp = null;
      _discoveryErrorText = 'UDP $discoveryPort 监听失败：$error';
      BugReportController.instance.log(
        '局域网发现 UDP 监听失败：$error',
      );
      _scheduleDiscoveryRebind();
      return;
    }
    if (_udp == null) return;
    _udp!.broadcastEnabled = true;
    try {
      _udp!.joinMulticast(
        InternetAddress(discoveryMulticastGroup),
      );
    } catch (error) {
      BugReportController.instance.log('局域网加入组播组失败：$error');
    }
    await _refreshLocalIdentity();
    if (_udp == null) return;
    _monitor ??= LanNetworkMonitor(_handleLocalAddressesChanged);
    unawaited(_monitor!.start());
    await _multicastLock.acquire();
    if (_udp == null) return;
    _discoveryErrorText = null;
    _retryAttempts = 0;
    _rebindTimer?.cancel();
    _rebindTimer = null;
    BugReportController.instance.log(
      '局域网发现监听已启动：UDP $discoveryPort，'
      '本机地址 ${_hosts.join(', ')}',
    );
    unawaited(_sendDiscoveryQuery());
    _queryTimer?.cancel();
    _queryTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => unawaited(_sendDiscoveryQuery()),
    );
    _udpSubscription = _udp!.listen(
      (event) {
        if (event != RawSocketEvent.read) return;
        final datagram = _udp?.receive();
        if (datagram == null) return;
        _receivedCount++;
        try {
          final map =
              jsonDecode(utf8.decode(datagram.data)) as Map<String, dynamic>;
          if (map['type'] == queryMessageType) {
            unawaited(_respondToDiscoveryQuery(datagram));
            return;
          }
          final endpoint = LanEndpoint.fromMap(map);
          if (_isSelfAnnouncement(endpoint)) return;
          final discoveryKey = '${endpoint.host}:${endpoint.port}';
          final now = DateTime.now();
          final lastLogAt = _lastSeenLog[discoveryKey];
          if (lastLogAt == null ||
              now.difference(lastLogAt) > const Duration(seconds: 10)) {
            _lastSeenLog[discoveryKey] = now;
            BugReportController.instance.log(
              '局域网发现收到广播：$discoveryKey'
              '${endpoint.model == null || endpoint.model!.isEmpty ? '' : '，型号 ${endpoint.model}'}',
            );
          }
          _discoveryErrorText = null;
          _foundController.add(endpoint);
        } catch (error) {
          _discoveryErrorText = 'UDP $discoveryPort 广播解析失败：$error';
          BugReportController.instance.log(
            '局域网发现广播解析失败：$error',
          );
        }
      },
      onError: (Object error) {
        _handleDatagramFailure(error);
      },
      onDone: () {
        _handleDatagramDone();
      },
    );
  }

  void _handleDatagramFailure(Object error) {
    if (_udp == null) return;
    _discoveryErrorText = 'UDP $discoveryPort 监听异常：$error';
    BugReportController.instance.log(
      '局域网发现 UDP 监听异常：$error',
    );
    unawaited(_closeDatagram().then((_) => _scheduleDiscoveryRebind()));
  }

  void _handleDatagramDone() {
    if (_closingUdp || _udp == null) return;
    _discoveryErrorText = 'UDP $discoveryPort 监听已关闭';
    BugReportController.instance.log(
      '局域网发现 UDP Socket 已关闭，将自动重建',
    );
    unawaited(_closeDatagram().then((_) => _scheduleDiscoveryRebind()));
  }

  void _scheduleDiscoveryRebind() {
    if (!_wantDiscovery || _rebindTimer != null) return;
    final delaySeconds = [1, 2, 4, 8, 10][_retryAttempts.clamp(0, 4)];
    _retryAttempts++;
    BugReportController.instance.log(
      '局域网发现将在 ${delaySeconds}s 后重建 UDP 监听',
    );
    _rebindTimer = Timer(Duration(seconds: delaySeconds), () async {
      _rebindTimer = null;
      if (!_wantDiscovery) return;
      await startDiscovery(rebind: true);
    });
  }

  Future<void> _closeDatagram() async {
    final datagram = _udp;
    final subscription = _udpSubscription;
    _udp = null;
    _udpSubscription = null;
    _queryTimer?.cancel();
    _queryTimer = null;
    if (datagram == null) return;
    _closingUdp = true;
    try {
      await subscription?.cancel();
      try {
        datagram.leaveMulticast(
          InternetAddress(discoveryMulticastGroup),
        );
      } catch (_) {
        // Socket 关闭时组播组成员资格会自动释放，离开失败可忽略。
      }
      datagram.close();
    } finally {
      _closingUdp = false;
    }
  }

  Future<void> _startAdvertiser(LanEndpoint endpoint) async {
    _advertised = endpoint;
    await startDiscovery();
    final targets = await _broadcastAddresses();
    BugReportController.instance.log(
      '被控端开始局域网广播：${endpoint.host}:${endpoint.port}，'
      '目标 ${targets.map((address) => address.address).join(', ')}',
    );
    _broadcastTimer?.cancel();
    _broadcastTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      final currentEndpoint = _advertised;
      final datagram = _udp;
      if (currentEndpoint == null || datagram == null) return;
      final payload = _announcementPayload(currentEndpoint);
      final broadcastTargets = await _broadcastAddresses();
      for (final target in broadcastTargets) {
        try {
          datagram.send(payload, target, discoveryPort);
          _sentCount++;
        } on SocketException catch (error) {
          final now = DateTime.now();
          if (_lastSendError != error.message ||
              _lastSendErrorAt == null ||
              now.difference(_lastSendErrorAt!) >
                  const Duration(seconds: 10)) {
            _lastSendError = error.message;
            _lastSendErrorAt = now;
            BugReportController.instance.log(
              '局域网广播发送失败 ${target.address}：$error',
            );
          }
        }
      }
    });
  }

  void _handleLocalAddressesChanged(List<String> addresses) {
    if (addresses.isEmpty) return;
    _hosts
      ..clear()
      ..addAll(addresses);
    _cachedTargets = null;
    final current = _advertised;
    if (current == null) {
      BugReportController.instance.log('局域网本机地址变化，已刷新发现查询目标');
      unawaited(_sendDiscoveryQuery());
      return;
    }
    final updated = current.copyWith(
      host: addresses.first,
      hosts: addresses,
    );
    _advertised = updated;
    BugReportController.instance.log(
      '局域网本机地址变化，广播端点更新为 ${updated.host}',
    );
    unawaited(_broadcastEndpointNow(updated));
  }

  Future<void> _broadcastEndpointNow(LanEndpoint endpoint) async {
    final datagram = _udp;
    if (datagram == null) return;
    final payload = _announcementPayload(endpoint);
    for (final target in await _broadcastAddresses()) {
      try {
        datagram.send(payload, target, discoveryPort);
      } catch (_) {
        // 单目标发送失败不影响其他目标和下一轮周期广播。
      }
    }
  }

  List<int> _announcementPayload(LanEndpoint endpoint) {
    return utf8.encode(jsonEncode(<String, dynamic>{
      'type': announcementMessageType,
      ...endpoint.toMap(),
    }));
  }

  Future<void> _sendDiscoveryQuery() async {
    final datagram = _udp;
    if (datagram == null || !_wantDiscovery) return;
    final payload = utf8.encode(jsonEncode(<String, dynamic>{
      'type': queryMessageType,
      'protocol': 1,
    }));
    for (final target in await _broadcastAddresses()) {
      try {
        datagram.send(payload, target, discoveryPort);
      } catch (_) {
        // 单个广播目标失败时继续尝试组播和其他网卡。
      }
    }
  }

  Future<void> _respondToDiscoveryQuery(Datagram query) async {
    final endpoint = _advertised;
    final datagram = _udp;
    if (endpoint == null || datagram == null) return;
    try {
      datagram.send(
        _announcementPayload(endpoint),
        query.address,
        query.port,
      );
    } catch (_) {
      // 单播响应失败时，周期广播仍会继续。
    }
  }

  Future<List<InternetAddress>> _broadcastAddresses() async {
    final cached = _cachedTargets;
    if (cached != null) return cached;

    final addresses = <InternetAddress>[];
    try {
      final interfaces = await NetworkInterface.list();
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (address.type != InternetAddressType.IPv4 || address.isLoopback) {
            continue;
          }
          for (final broadcast in LanAddressUtils.directedBroadcasts(
            address.address,
          )) {
            final broadcastAddress = InternetAddress(broadcast);
            if (!addresses.contains(broadcastAddress)) {
              addresses.add(broadcastAddress);
            }
          }
        }
      }
    } catch (_) {
      // 无法枚举网卡时退回受限广播地址。
    }
    final limitedBroadcast = InternetAddress('255.255.255.255');
    if (!addresses.contains(limitedBroadcast)) {
      addresses.add(limitedBroadcast);
    }
    final multicastGroup = InternetAddress(discoveryMulticastGroup);
    if (!addresses.contains(multicastGroup)) {
      addresses.add(multicastGroup);
    }
    _cachedTargets = addresses;
    return addresses;
  }

  Future<List<String>> _localIPv4Addresses() {
    return LanAddressUtils.localIPv4Addresses();
  }

  Future<void> _refreshLocalIdentity() async {
    if (_hosts.isEmpty) {
      _hosts.addAll(await _localIPv4Addresses());
    }
    final deviceId = _deviceId;
    if (deviceId != null && deviceId.isNotEmpty) return;
    try {
      final identity = await DeviceInfoController.instance.getIdentity();
      _deviceId = identity.deviceId;
    } catch (_) {
      // 设备标识不可用时仅按本机 IP 过滤。
    }
  }

  bool _isSelfAnnouncement(LanEndpoint endpoint) {
    if (_hosts.contains(endpoint.host)) return true;
    if (endpoint.hosts.any(_hosts.contains)) return true;
    final deviceId = endpoint.deviceId?.trim() ?? '';
    return deviceId.isNotEmpty && deviceId == _deviceId;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final ongoing = _resuming;
    if (ongoing != null) return;
    final future = _handleResumed();
    _resuming = future;
    future.whenComplete(() => _resuming = null);
  }

  Future<void> _handleResumed() async {
    _cachedTargets = null;
    final currentAddresses = await _localIPv4Addresses();
    var networkChanged = false;
    if (currentAddresses.isNotEmpty) {
      final previous = _hosts.toSet();
      networkChanged = previous.length != currentAddresses.length ||
          !previous.containsAll(currentAddresses);
      if (networkChanged) {
        _hosts
          ..clear()
          ..addAll(currentAddresses);
      }
    }

    if (_hostServer == null && !_wantDiscovery) return;

    // 健康 Socket 在普通回前台时不强制重绑，避免每次解锁/切后台都打印
    // “监听已启动”。只有网络地址变化、Socket 已失效或需要首次启动时才重建。
    if (_udp != null && !networkChanged) {
      await _multicastLock.acquire();
      unawaited(_sendDiscoveryQuery());
      return;
    }
    await startDiscovery(rebind: _udp != null);
  }

  Future<void> stop() async {
    WidgetsBinding.instance.removeObserver(this);
    _wantDiscovery = false;
    _rebindTimer?.cancel();
    _rebindTimer = null;
    _monitor?.stop();
    _monitor = null;
    _advertised = null;
    await _closeHostListener();
    await _closeDatagram();
    _cachedTargets = null;
    _hosts.clear();
    _deviceId = null;
    _discoveryErrorText = null;
    _lastSendError = null;
    _lastSendErrorAt = null;
    unawaited(_multicastLock.release());
    await _foundController.close();
  }
}
