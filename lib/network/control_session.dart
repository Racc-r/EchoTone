import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../core/bug_report.dart';
import '../core/device_info.dart';
import '../remote/control_event.dart';
import 'lan_endpoint.dart';

/// 主控/被控之间的独立控制会话（TCP 47821，与配对发现端口 47822 对应）。
///
/// 设计边界：
/// - 控制帧与投屏/聊天/文件帧分离，走配对阶段建立的独立 Socket；
/// - 验证码配对校验沿用上层 `PairController`，本会话不在网络层另做 HMAC 握手；
/// - 会话只负责控制事件的序列化、分帧收发与断线状态；真正的原生触摸注入由
///   被控端 Android 无障碍服务承接，Dart 侧通过回调把事件交给原生通道。
///
/// 协议为“JSON 头行 + 换行”，控制帧无二进制载荷：
/// `{"type":"control","action":"down","x":0.5,"y":0.5,"timestampMs":...}\n`
class ControlSession extends ChangeNotifier {
  static const int servicePort = 47821;
  static const int discoveryPort = 47822;

  ServerSocket? _server;
  Socket? _socket;
  StreamSubscription<List<int>>? _subscription;
  final BytesBuilder _buffer = BytesBuilder();

  LanEndpoint? _localEndpoint;
  LanEndpoint? _peer;
  bool _connected = false;
  bool _disposed = false;

  /// 收到主控触控事件后的回调；由被控端页面/控制器注册，转交原生注入通道。
  void Function(ControlEvent event)? onControlEvent;

  ControlSession();

  bool get isConnected => _socket != null && _connected;
  bool get isHosting => _server != null;
  bool get isActive => isHosting || isConnected;
  LanEndpoint? get localEndpoint => _localEndpoint;
  LanEndpoint? get peer => _peer;

  /// 被控端：绑定控制监听端口。验证码与对端准入仍由上层配对流程决定。
  Future<LanEndpoint> startHost() async {
    _server?.close();
    _server = await ServerSocket.bind(InternetAddress.anyIPv4, servicePort);
    final localIp = await _localIPv4();
    final identity = await DeviceInfoController.instance.getIdentity();
    _localEndpoint = LanEndpoint(
      host: localIp ?? '0.0.0.0',
      port: _server!.port,
      model: identity.model,
      deviceId: identity.deviceId,
      androidId: identity.androidId,
      imei: identity.imei,
      isLocal: true,
    );
    _server!.listen(_onIncomingSocket);
    notifyListeners();
    return _localEndpoint!;
  }

  /// 主控端：连接被控端控制端口。
  Future<void> connect(LanEndpoint endpoint) async {
    if (endpoint.isSelfEndpoint(_localEndpoint)) {
      throw StateError('不能连接自己：本机端点不能作为控制对端');
    }
    final socket = await Socket.connect(endpoint.host, endpoint.port);
    _attachSocket(socket, endpoint);
    _connected = true;
    notifyListeners();
  }

  /// 主控端发送一条触控事件；未连接或已断开时静默丢弃。
  Future<void> sendControlEvent(ControlEvent event) async {
    final socket = _socket;
    if (socket == null || !_connected || _disposed) return;
    try {
      socket.add(event.encodeHeader());
      await socket.flush();
    } catch (error) {
      BugReportController.instance.log('控制事件发送失败：$error');
      _handleDisconnect();
    }
  }

  Future<void> stop() async {
    _subscription?.cancel();
    _subscription = null;
    await _socket?.close();
    _socket = null;
    await _server?.close();
    _server = null;
    _buffer.clear();
    _connected = false;
    _peer = null;
    notifyListeners();
  }

  void _onIncomingSocket(Socket socket) {
    final remoteAddress = socket.remoteAddress.address;
    final localHost = _localEndpoint?.host;
    if (remoteAddress == '127.0.0.1' ||
        remoteAddress == '::1' ||
        (localHost != null && remoteAddress == localHost)) {
      unawaited(socket.close());
      return;
    }
    final remote = LanEndpoint(
      host: remoteAddress,
      port: socket.remotePort,
    );
    _attachSocket(socket, remote);
    _connected = true;
    notifyListeners();
  }

  void _attachSocket(Socket socket, LanEndpoint endpoint) {
    _subscription?.cancel();
    unawaited(_socket?.close());
    _socket = socket;
    _peer = endpoint;
    _buffer.clear();
    _subscription = socket.listen(
      _onSocketData,
      onError: (_) => _handleDisconnect(),
      onDone: _handleDisconnect,
    );
  }

  void _onSocketData(List<int> data) {
    _buffer.add(data);
    final bytes = _buffer.toBytes();
    var offset = 0;
    while (offset < bytes.length) {
      int? newline;
      for (var i = offset; i < bytes.length; i++) {
        if (bytes[i] == 10) {
          newline = i;
          break;
        }
      }
      if (newline == null) break;
      final headerBytes = bytes.sublist(offset, newline);
      offset = newline + 1;
      if (headerBytes.isEmpty) continue;

      Map<String, dynamic> header;
      try {
        header = jsonDecode(utf8.decode(headerBytes)) as Map<String, dynamic>;
      } catch (_) {
        continue;
      }
      if (header['type'] != 'control') continue;

      try {
        final event = ControlEvent.decodeHeader(header);
        onControlEvent?.call(event);
      } catch (error) {
        BugReportController.instance.log('控制事件解析失败：$error');
      }
    }
    if (offset > 0) {
      final leftover = bytes.sublist(offset);
      _buffer.clear();
      _buffer.add(leftover);
    }
  }

  void _handleDisconnect() {
    if (!_connected) return;
    _connected = false;
    _subscription?.cancel();
    _subscription = null;
    unawaited(_socket?.close());
    _socket = null;
    _peer = null;
    _buffer.clear();
    notifyListeners();
  }

  Future<String?> _localIPv4() async {
    final interfaces = await NetworkInterface.list();
    for (final interface in interfaces) {
      for (final address in interface.addresses) {
        if (address.type == InternetAddressType.IPv4 && !address.isLoopback) {
          return address.address;
        }
      }
    }
    return null;
  }

  @override
  void dispose() {
    _disposed = true;
    _subscription?.cancel();
    _subscription = null;
    unawaited(_socket?.close());
    _socket = null;
    unawaited(_server?.close());
    _server = null;
    _buffer.clear();
    _connected = false;
    _peer = null;
    super.dispose();
  }
}
