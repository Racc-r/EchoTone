import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';

import '../core/bug_report.dart';
import '../core/device_info.dart';
import '../core/wifi_multicast_controller.dart';
import 'connection_offer.dart';
import 'lan_endpoint.dart';

/// 局域网发现与 TCP 服务端点。
///
/// 被控端：绑定配对 TCP 端口，并周期性通过 UDP 广播本机端点；
/// 主控端：监听 UDP 广播收集对端端点，验证码匹配后通过 TCP Socket 连接被控端。
class LanDiscovery with WidgetsBindingObserver {
  static const int defaultServicePort = 47821;
  static const int discoveryPort = 47822;

  ServerSocket? _server;
  RawDatagramSocket? _datagram;
  RawDatagramSocket? _sender;
  List<InternetAddress>? _cachedBroadcastAddresses;
  final Set<String> _localHosts = <String>{};
  String? _localDeviceId;
  Timer? _advertiseTimer;
  Future<LanEndpoint>? _startHostFuture;
  final StreamController<LanEndpoint> _found =
      StreamController<LanEndpoint>.broadcast();
  Future<bool> Function(Socket socket, LanEndpoint endpoint)? confirmIncoming;
  void Function(LanEndpoint endpoint)? onPeerClosed;
  IncomingConnectionGate? _connectionGate;
  final WifiMulticastController _multicast = WifiMulticastController.instance;

  LanDiscovery() {
    WidgetsBinding.instance.addObserver(this);
  }

  Stream<LanEndpoint> get found => _found.stream;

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
    final localAddresses = await _localIPv4Addresses();
    final localIp = localAddresses.isEmpty ? null : localAddresses.first;
    _localHosts
      ..clear()
      ..addAll(localAddresses);
    final identity = await DeviceInfoController.instance.getIdentity();
    _localDeviceId = identity.deviceId;
    final endpoint = LanEndpoint(
      host: localIp ?? '0.0.0.0',
      port: _server!.port,
      pairingCode: pairingCode,
      model: identity.model,
      nickname: nickname?.trim(),
      deviceId: identity.deviceId,
      androidId: identity.androidId,
      imei: identity.imei,
      isLocal: true,
    );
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
      final gate = _connectionGate;
      final offer = gate?.evaluate(remoteHost: remote.host) ??
          ConnectionOfferDecision.accept();
      if (!offer.accept) {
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
        gate?.markDeclined(remote.host, remote.deviceId);
        await ConnectionRejection.rejectSocket(
          socket,
          ConnectionOfferReasons.userDenied,
        );
        return;
      }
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
    if (rebind) {
      _datagram?.close();
      _datagram = null;
    }
    if (_datagram != null) return;
    try {
      _datagram = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
      );
    } catch (_) {
      _datagram = null;
      return;
    }
    if (_datagram == null) return;
    _datagram!.broadcastEnabled = true;
    await _refreshLocalIdentity();
    try {
      _sender ??= await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      _sender!.broadcastEnabled = true;
    } catch (_) {
      _sender = null;
    }
    if (_datagram == null) return;
    await _multicast.acquire();
    if (_datagram == null) return;
    _datagram!.listen((event) {
      if (event != RawSocketEvent.read) return;
      final datagram = _datagram?.receive();
      if (datagram == null) return;
      try {
        final map =
            jsonDecode(utf8.decode(datagram.data)) as Map<String, dynamic>;
        final endpoint = LanEndpoint.fromMap(map);
        if (_isSelfAnnouncement(endpoint)) return;
        _found.add(endpoint);
      } catch (_) {
        // 忽略损坏的发现广播包。
      }
    });
  }

  Future<void> _startAdvertiser(LanEndpoint endpoint) async {
    await startDiscovery();
    _advertiseTimer ??= Timer.periodic(const Duration(seconds: 2), (_) async {
      final datagram = _datagram;
      if (datagram == null) return;
      final payload = utf8.encode(jsonEncode(endpoint.toMap()));
      final sender = _sender ?? _datagram;
      if (sender == null) return;
      final targets = await _broadcastAddresses();
      for (final target in targets) {
        try {
          sender.send(payload, target, discoveryPort);
        } on SocketException catch (error) {
          BugReportController.instance.log('配对 UDP 广播失败：$error');
        }
      }
    });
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
          final octets = address.address.split('.').map(int.parse).toList();
          final broadcast = '${octets[0]}.${octets[1]}.${octets[2]}.255';
          final broadcastAddress = InternetAddress(broadcast);
          if (!addresses.contains(broadcastAddress)) {
            addresses.add(broadcastAddress);
          }
        }
      }
    } catch (_) {
      // 无法枚举网卡时退回受限广播地址。
    }
    if (addresses.isEmpty) {
      addresses.add(InternetAddress('255.255.255.255'));
    }
    _cachedBroadcastAddresses = addresses;
    return addresses;
  }

  Future<List<String>> _localIPv4Addresses() async {
    final addresses = <String>[];
    try {
      final interfaces = await NetworkInterface.list();
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (address.type == InternetAddressType.IPv4 &&
              !address.isLoopback &&
              !addresses.contains(address.address)) {
            addresses.add(address.address);
          }
        }
      }
    } catch (_) {
      // 枚举失败时保留空列表，不影响已绑定的监听 socket。
    }
    return addresses;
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
    final deviceId = endpoint.deviceId?.trim() ?? '';
    return deviceId.isNotEmpty && deviceId == _localDeviceId;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _server != null) {
      _cachedBroadcastAddresses = null;
      unawaited(startDiscovery(rebind: true));
    }
  }

  Future<void> stop() async {
    WidgetsBinding.instance.removeObserver(this);
    await _closeHostListener();
    _datagram?.close();
    _datagram = null;
    _sender?.close();
    _sender = null;
    _cachedBroadcastAddresses = null;
    _localHosts.clear();
    _localDeviceId = null;
    unawaited(_multicast.release());
    await _found.close();
  }
}
