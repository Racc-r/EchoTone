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

  ServerSocket? _server;
  RawDatagramSocket? _datagram;
  StreamSubscription<RawSocketEvent>? _datagramSubscription;
  Timer? _discoveryQueryTimer;
  List<InternetAddress>? _cachedBroadcastAddresses;
  final Set<String> _localHosts = <String>{};
  String? _localDeviceId;
  Timer? _advertiseTimer;
  Timer? _discoveryRebindTimer;
  LanNetworkMonitor? _networkMonitor;
  LanEndpoint? _advertisedEndpoint;
  int _discoveryRetryAttempts = 0;
  Future<LanEndpoint>? _startHostFuture;
  final StreamController<LanEndpoint> _found =
      StreamController<LanEndpoint>.broadcast();
  Future<bool> Function(Socket socket, LanEndpoint endpoint)? confirmIncoming;
  void Function(LanEndpoint endpoint)? onPeerClosed;
  IncomingConnectionGate? _connectionGate;
  final WifiMulticastController _multicast = WifiMulticastController.instance;
  bool _discoveryWanted = false;
  bool _closingDatagram = false;
  Future<void>? _resumeFuture;
  String? _lastDiscoveryError;
  String? _lastBroadcastSendError;
  DateTime? _lastBroadcastSendErrorAt;
  int _receivedBroadcastCount = 0;
  int _sentBroadcastCount = 0;
  final Map<String, DateTime> _lastDiscoveryLogAt = <String, DateTime>{};

  LanDiscovery() {
    WidgetsBinding.instance.addObserver(this);
  }

  Stream<LanEndpoint> get found => _found.stream;

  bool get isDiscovering => _datagram != null;

  List<String> get localAddresses => List<String>.unmodifiable(_localHosts);

  String? get discoveryError => _lastDiscoveryError;

  int get receivedBroadcastCount => _receivedBroadcastCount;

  int get sentBroadcastCount => _sentBroadcastCount;

  /// 主控端发起连接前登记本机主动连接，供被控端判断是否属于双方同时互连。
  void markOutgoingAttempt(LanEndpoint endpoint) {
    _connectionGate?.markOutgoingAttempt(
      endpoint.host,
      endpoint.deviceId,
    );
  }

  void clearOutgoingAttempt() {
    _connectionGate?.clearOutgoingAttempt();
  }

  /// 被控端启动 TCP 监听并开始 UDP 端点广播。
  Future<LanEndpoint> startHost({
    required String pairingCode,
    String? nickname,
    int port = defaultServicePort,
  }) {
    final ongoing = _startHostFuture;
    if (ongoing != null) return ongoing;

    final future = _startHostInternal(
      pairingCode: pairingCode,
      nickname: nickname,
      port: port,
    );
    _startHostFuture = future;
    future.then(
      (_) => _startHostFuture = null,
      onError: (_) => _startHostFuture = null,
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
    _server = await ServerSocket.bind(InternetAddress.anyIPv4, port);
    final localInterfaces = await LanAddressUtils.localInterfaces();
    final localAddresses =
        localInterfaces.map((item) => item.address).toList(growable: false);
    final localIp = LanAddressUtils.preferredAddress(localInterfaces);
    _localHosts
      ..clear()
      ..addAll(localAddresses);
    final identity = await DeviceInfoController.instance.getIdentity();
    _localDeviceId = identity.deviceId;
    final endpoint = LanEndpoint(
      host: localIp ?? '0.0.0.0',
      hosts: localAddresses,
      port: _server!.port,
      pairingCode: pairingCode,
      model: identity.model,
      nickname: nickname?.trim(),
      deviceId: identity.deviceId,
      androidId: identity.androidId,
      imei: identity.imei,
      isLocal: true,
    );
    _advertisedEndpoint = endpoint;
    _networkMonitor?.stop();
    _networkMonitor = LanNetworkMonitor(_handleLocalAddressesChanged);
    unawaited(_networkMonitor!.start());
    _connectionGate = IncomingConnectionGate(
      localDeviceId: identity.deviceId,
      localHost: localIp,
    );
    _server!.listen((socket) async {
      final remote = LanEndpoint(
        host: socket.remoteAddress.address,
        port: socket.remotePort,
        pairingCode: pairingCode,
      );
      BugReportController.instance.log(
        '局域网 TCP 接入：${remote.host}:${remote.port}',
      );
      final gate = _connectionGate;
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
      _found.add(remote);
    });
    await _startAdvertiser(endpoint);
    return endpoint;
  }

  Future<void> _closeHostListener() async {
    _advertiseTimer?.cancel();
    _advertiseTimer = null;
    _connectionGate?.reset();
    _connectionGate = null;
    final server = _server;
    _server = null;
    await server?.close();
  }

  /// 主控端启动 UDP 端点监听。
  Future<void> startDiscovery({bool rebind = false}) async {
    _discoveryWanted = true;
    if (rebind) {
      await _closeDatagram();
    }
    if (_datagram != null) return;
    _discoveryRebindTimer?.cancel();
    _discoveryRebindTimer = null;
    try {
      _datagram = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
      );
    } catch (error) {
      _datagram = null;
      _lastDiscoveryError = 'UDP $discoveryPort 监听失败：$error';
      BugReportController.instance.log(
        '局域网发现 UDP 监听失败：$error',
      );
      _scheduleDiscoveryRebind();
      return;
    }
    if (_datagram == null) return;
    _datagram!.broadcastEnabled = true;
    try {
      _datagram!.joinMulticast(
        InternetAddress(discoveryMulticastGroup),
      );
    } catch (error) {
      BugReportController.instance.log('局域网加入组播组失败：$error');
    }
    await _refreshLocalIdentity();
    if (_datagram == null) return;
    _networkMonitor ??= LanNetworkMonitor(_handleLocalAddressesChanged);
    unawaited(_networkMonitor!.start());
    await _multicast.acquire();
    if (_datagram == null) return;
    _lastDiscoveryError = null;
    _discoveryRetryAttempts = 0;
    _discoveryRebindTimer?.cancel();
    _discoveryRebindTimer = null;
    BugReportController.instance.log(
      '局域网发现监听已启动：UDP $discoveryPort，'
      '本机地址 ${_localHosts.join(', ')}',
    );
    unawaited(_sendDiscoveryQuery());
    _discoveryQueryTimer?.cancel();
    _discoveryQueryTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => unawaited(_sendDiscoveryQuery()),
    );
    _datagramSubscription = _datagram!.listen(
      (event) {
        if (event != RawSocketEvent.read) return;
        final datagram = _datagram?.receive();
        if (datagram == null) return;
        _receivedBroadcastCount++;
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
          final lastLogAt = _lastDiscoveryLogAt[discoveryKey];
          if (lastLogAt == null ||
              now.difference(lastLogAt) > const Duration(seconds: 10)) {
            _lastDiscoveryLogAt[discoveryKey] = now;
            BugReportController.instance.log(
              '局域网发现收到广播：$discoveryKey'
              '${endpoint.model == null || endpoint.model!.isEmpty ? '' : '，型号 ${endpoint.model}'}',
            );
          }
          _lastDiscoveryError = null;
          _found.add(endpoint);
        } catch (error) {
          _lastDiscoveryError = 'UDP $discoveryPort 广播解析失败：$error';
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
    if (_datagram == null) return;
    _lastDiscoveryError = 'UDP $discoveryPort 监听异常：$error';
    BugReportController.instance.log(
      '局域网发现 UDP 监听异常：$error',
    );
    unawaited(_closeDatagram().then((_) => _scheduleDiscoveryRebind()));
  }

  void _handleDatagramDone() {
    if (_closingDatagram || _datagram == null) return;
    _lastDiscoveryError = 'UDP $discoveryPort 监听已关闭';
    BugReportController.instance.log(
      '局域网发现 UDP Socket 已关闭，将自动重建',
    );
    unawaited(_closeDatagram().then((_) => _scheduleDiscoveryRebind()));
  }

  void _scheduleDiscoveryRebind() {
    if (!_discoveryWanted || _discoveryRebindTimer != null) return;
    final delaySeconds = [1, 2, 4, 8, 10][_discoveryRetryAttempts.clamp(0, 4)];
    _discoveryRetryAttempts++;
    BugReportController.instance.log(
      '局域网发现将在 ${delaySeconds}s 后重建 UDP 监听',
    );
    _discoveryRebindTimer = Timer(Duration(seconds: delaySeconds), () async {
      _discoveryRebindTimer = null;
      if (!_discoveryWanted) return;
      await startDiscovery(rebind: true);
    });
  }

  Future<void> _closeDatagram() async {
    final datagram = _datagram;
    final subscription = _datagramSubscription;
    _datagram = null;
    _datagramSubscription = null;
    _discoveryQueryTimer?.cancel();
    _discoveryQueryTimer = null;
    if (datagram == null) return;
    _closingDatagram = true;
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
      _closingDatagram = false;
    }
  }

  Future<void> _startAdvertiser(LanEndpoint endpoint) async {
    _advertisedEndpoint = endpoint;
    await startDiscovery();
    final targets = await _broadcastAddresses();
    BugReportController.instance.log(
      '被控端开始局域网广播：${endpoint.host}:${endpoint.port}，'
      '目标 ${targets.map((address) => address.address).join(', ')}',
    );
    _advertiseTimer?.cancel();
    _advertiseTimer = Timer.periodic(const Duration(seconds: 2), (_) async {
      final currentEndpoint = _advertisedEndpoint;
      final datagram = _datagram;
      if (currentEndpoint == null || datagram == null) return;
      final payload = _announcementPayload(currentEndpoint);
      final broadcastTargets = await _broadcastAddresses();
      for (final target in broadcastTargets) {
        try {
          datagram.send(payload, target, discoveryPort);
          _sentBroadcastCount++;
        } on SocketException catch (error) {
          final now = DateTime.now();
          if (_lastBroadcastSendError != error.message ||
              _lastBroadcastSendErrorAt == null ||
              now.difference(_lastBroadcastSendErrorAt!) >
                  const Duration(seconds: 10)) {
            _lastBroadcastSendError = error.message;
            _lastBroadcastSendErrorAt = now;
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
    _localHosts
      ..clear()
      ..addAll(addresses);
    _cachedBroadcastAddresses = null;
    final current = _advertisedEndpoint;
    if (current == null) {
      BugReportController.instance.log('局域网本机地址变化，已刷新发现查询目标');
      unawaited(_sendDiscoveryQuery());
      return;
    }
    final updated = current.copyWith(
      host: addresses.first,
      hosts: addresses,
    );
    _advertisedEndpoint = updated;
    BugReportController.instance.log(
      '局域网本机地址变化，广播端点更新为 ${updated.host}',
    );
    unawaited(_broadcastEndpointNow(updated));
  }

  Future<void> _broadcastEndpointNow(LanEndpoint endpoint) async {
    final datagram = _datagram;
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
    final datagram = _datagram;
    if (datagram == null || !_discoveryWanted) return;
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
    final endpoint = _advertisedEndpoint;
    final datagram = _datagram;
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
    final cached = _cachedBroadcastAddresses;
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
    _cachedBroadcastAddresses = addresses;
    return addresses;
  }

  Future<List<String>> _localIPv4Addresses() {
    return LanAddressUtils.localIPv4Addresses();
  }

  Future<void> _refreshLocalIdentity() async {
    if (_localHosts.isEmpty) {
      _localHosts.addAll(await _localIPv4Addresses());
    }
    final deviceId = _localDeviceId;
    if (deviceId != null && deviceId.isNotEmpty) return;
    try {
      final identity = await DeviceInfoController.instance.getIdentity();
      _localDeviceId = identity.deviceId;
    } catch (_) {
      // 设备标识不可用时仅按本机 IP 过滤。
    }
  }

  bool _isSelfAnnouncement(LanEndpoint endpoint) {
    if (_localHosts.contains(endpoint.host)) return true;
    if (endpoint.hosts.any(_localHosts.contains)) return true;
    final deviceId = endpoint.deviceId?.trim() ?? '';
    return deviceId.isNotEmpty && deviceId == _localDeviceId;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) return;
    final ongoing = _resumeFuture;
    if (ongoing != null) return;
    final future = _handleResumed();
    _resumeFuture = future;
    future.whenComplete(() => _resumeFuture = null);
  }

  Future<void> _handleResumed() async {
    _cachedBroadcastAddresses = null;
    final currentAddresses = await _localIPv4Addresses();
    var networkChanged = false;
    if (currentAddresses.isNotEmpty) {
      final previous = _localHosts.toSet();
      networkChanged = previous.length != currentAddresses.length ||
          !previous.containsAll(currentAddresses);
      if (networkChanged) {
        _localHosts
          ..clear()
          ..addAll(currentAddresses);
      }
    }

    if (_server == null && !_discoveryWanted) return;

    // 健康 Socket 在普通回前台时不强制重绑，避免每次解锁/切后台都打印
    // “监听已启动”。只有网络地址变化、Socket 已失效或需要首次启动时才重建。
    if (_datagram != null && !networkChanged) {
      await _multicast.acquire();
      unawaited(_sendDiscoveryQuery());
      return;
    }
    await startDiscovery(rebind: _datagram != null);
  }

  Future<void> stop() async {
    WidgetsBinding.instance.removeObserver(this);
    _discoveryWanted = false;
    _discoveryRebindTimer?.cancel();
    _discoveryRebindTimer = null;
    _networkMonitor?.stop();
    _networkMonitor = null;
    _advertisedEndpoint = null;
    await _closeHostListener();
    await _closeDatagram();
    _cachedBroadcastAddresses = null;
    _localHosts.clear();
    _localDeviceId = null;
    _lastDiscoveryError = null;
    _lastBroadcastSendError = null;
    _lastBroadcastSendErrorAt = null;
    unawaited(_multicast.release());
    await _found.close();
  }
}
