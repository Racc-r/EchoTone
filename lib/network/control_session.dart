import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';

import '../core/bug_report.dart';
import '../core/device_info.dart';
import '../remote/control_event.dart';
import 'connection_offer.dart';
import 'lan_addresses.dart';
import 'lan_endpoint.dart';
import 'lan_socket_helpers.dart';

/// 主控/被控之间的控制事件会话，协议为“JSON 头行 + 换行”。
class ControlSession extends ChangeNotifier {
  ControlSession();

  static const int servicePort = 47821;
  static const int discoveryPort = 47822;
  static const Duration acceptanceTimeout = Duration(seconds: 60);
  static const String acceptanceTimeoutMessage = '等待被控端确认连接超时';
  static const Duration heartbeatInterval = Duration(seconds: 5);
  static const Duration heartbeatTimeout = Duration(seconds: 30);
  static const Duration reconnectConnectTimeout = Duration(seconds: 5);
  static const String connectionClosedType = 'connection_closed';

  Socket? _socket;
  StreamSubscription<List<int>>? _subscription;
  final BytesBuilder _buffer = BytesBuilder();
  LanEndpoint? _localEndpoint;
  LanEndpoint? _peer;
  bool _connected = false;
  bool _accepted = false;
  bool _disposed = false;
  bool _clientSide = false;
  bool _peerEndedManually = false;
  String? _rejectionReason;
  Completer<void>? _acceptedCompleter;
  Timer? _reconnectTimer;
  LanEndpoint? _reconnectEndpoint;
  int _reconnectAttempts = 0;
  Timer? _heartbeatTimer;
  DateTime _lastInboundAt = DateTime.now();
  bool _peerHeartbeat = false;
  int _connectionGeneration = 0;

  void Function(ControlEvent event)? onControlEvent;

  bool get isConnected => _socket != null && _connected;
  bool get isReconnecting => _reconnectTimer != null;
  bool get isHosting => false;
  bool get isActive => isConnected;
  String? get rejectionReason => _rejectionReason;
  bool get peerEndedManually => _peerEndedManually;
  bool get isAccepted => _accepted;
  LanEndpoint? get localEndpoint => _localEndpoint;
  LanEndpoint? get peer => _peer;

  Future<void> sendConnectionAccepted() async {
    final socket = _socket;
    if (socket == null || !_connected || _disposed) return;
    try {
      final frame = jsonEncode({
        'type': 'connection_accepted',
        'heartbeat': true,
      });
      socket.add(utf8.encode('$frame\n'));
      await socket.flush();
      BugReportController.instance.log('已发送控制连接确认');
    } catch (error) {
      BugReportController.instance.log('连接确认发送失败：$error');
      _handleDisconnect();
    }
  }

  Future<void> sendConnectionEnded({String reason = 'user_end'}) async {
    final socket = _socket;
    if (socket == null || !_connected || _disposed) return;
    try {
      final frame = jsonEncode({
        'type': connectionClosedType,
        'reason': reason,
      });
      socket.add(utf8.encode('$frame\n'));
      await socket.flush().timeout(const Duration(milliseconds: 500));
      BugReportController.instance.log('已发送控制连接手动结束通知');
    } catch (error) {
      BugReportController.instance.log('控制连接结束通知发送失败：$error');
    }
  }

  Future<LanEndpoint> startHost() async {
    final localIp = await _localIPv4();
    final identity = await DeviceInfoController.instance.getIdentity();
    _localEndpoint = LanEndpoint(
      host: localIp ?? '0.0.0.0',
      port: servicePort,
      model: identity.model,
      deviceId: identity.deviceId,
      androidId: identity.androidId,
      imei: identity.imei,
      isLocal: true,
    );
    notifyListeners();
    return _localEndpoint!;
  }

  void attachSocket(Socket socket, LanEndpoint endpoint) {
    _cancelReconnect();
    _rejectionReason = null;
    _peerEndedManually = false;
    _accepted = true;
    _acceptedCompleter = null;
    _clientSide = false;
    _attachSocket(socket, endpoint);
    _connected = true;
    notifyListeners();
  }

  Future<void> connect(LanEndpoint endpoint) async {
    if (endpoint.isSelfEndpoint(_localEndpoint)) {
      throw StateError('不能连接自己：本机端点不能作为控制对端');
    }
    // 手动重新连接前先取消上一次自动重连，避免旧定时器/旧异步重连
    // 在新的握手过程中再次插入 Socket。
    _cancelReconnect();
    final generation = ++_connectionGeneration;
    _clientSide = true;
    _reconnectEndpoint = endpoint;
    _reconnectAttempts = 0;
    _rejectionReason = null;
    _peerEndedManually = false;
    _accepted = false;
    _acceptedCompleter = Completer<void>();
    final socket = endpoint.socket ??
        await connectLanSocket(
          endpoint.host,
          endpoint.port,
          timeout: reconnectConnectTimeout,
        );
    if (_disposed || generation != _connectionGeneration) {
      try {
        await socket.close();
      } catch (_) {}
      throw StateError('连接已取消');
    }
    configureLanSocket(socket);
    _attachSocket(socket, endpoint);
    _connected = true;
    notifyListeners();
    await _acceptedCompleter!.future.timeout(
      acceptanceTimeout,
      onTimeout: () {
        _acceptedCompleter = null;
        _handleDisconnect();
        throw TimeoutException(acceptanceTimeoutMessage);
      },
    );
  }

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
    _connectionGeneration++;
    _cancelReconnect();
    _cancelHeartbeat();
    final completer = _acceptedCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(StateError('连接已取消'));
    }
    _acceptedCompleter = null;
    final socket = _socket;
    final subscription = _subscription;
    _socket = null;
    _subscription = null;
    await _closeSocket(socket, subscription);
    _buffer.clear();
    _connected = false;
    _peer = null;
    _clientSide = false;
    _rejectionReason = null;
    notifyListeners();
  }

  Future<void> _closeSocket(
    Socket? socket,
    StreamSubscription<List<int>>? subscription,
  ) async {
    if (subscription != null) {
      try {
        await subscription.cancel();
      } catch (_) {}
    }
    if (socket == null) return;
    try {
      await socket.close();
    } catch (_) {
      try {
        socket.destroy();
      } catch (_) {}
    }
  }

  void _detachCurrentSocket() {
    final socket = _socket;
    final subscription = _subscription;
    _socket = null;
    _subscription = null;
    unawaited(_closeSocket(socket, subscription));
  }

  void _attachSocket(Socket socket, LanEndpoint endpoint) {
    _cancelHeartbeat();
    _detachCurrentSocket();
    configureLanSocket(socket);
    _socket = socket;
    _peer = endpoint;
    _lastInboundAt = DateTime.now();
    _peerHeartbeat = false;
    BugReportController.instance.log(
      '控制通道 Socket 已接入：${endpoint.host}:${endpoint.port}',
    );
    _buffer.clear();
    _subscription = socket.listen(
      _onSocketData,
      onError: (error) => _handleDisconnect(error: error),
      onDone: () => _handleDisconnect(reason: 'socket done'),
    );
    _startHeartbeat();
  }

  void _onSocketData(List<int> data) {
    _lastInboundAt = DateTime.now();
    _buffer.add(data);
    final bytes = _buffer.toBytes();
    var offset = 0;
    while (offset < bytes.length) {
      var newline = -1;
      for (var i = offset; i < bytes.length; i++) {
        if (bytes[i] == 10) {
          newline = i;
          break;
        }
      }
      if (newline < 0) break;
      final headerBytes = bytes.sublist(offset, newline);
      offset = newline + 1;
      if (headerBytes.isEmpty) continue;
      Map<String, dynamic> header;
      try {
        header = jsonDecode(utf8.decode(headerBytes)) as Map<String, dynamic>;
      } catch (_) {
        continue;
      }
      final type = header['type'];
      if (type == 'ping') {
        _peerHeartbeat = true;
        unawaited(_sendHeartbeatPong());
        continue;
      }
      if (type == 'pong') {
        _peerHeartbeat = true;
        continue;
      }
      if (type == connectionClosedType) {
        final reason = header['reason']?.toString() ?? 'user_end';
        _peerEndedManually = true;
        BugReportController.instance.log('收到主控端手动结束控制连接：$reason');
        _handleDisconnect(reason: 'peer manually ended: $reason');
        return;
      }
      if (type == ConnectionRejection.type) {
        final reason = ConnectionRejection.reasonFromHeader(header) ??
            ConnectionOfferReasons.rejected;
        _handleExplicitRejection(reason);
        return;
      }
      if (type == 'connection_accepted') {
        _accepted = true;
        _peerHeartbeat = header['heartbeat'] == true || _peerHeartbeat;
        BugReportController.instance.log('主控端收到控制连接确认');
        final completer = _acceptedCompleter;
        if (completer != null && !completer.isCompleted) completer.complete();
        continue;
      }
      if (type != 'control') continue;
      try {
        onControlEvent?.call(ControlEvent.decodeHeader(header));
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

  void _handleExplicitRejection(String reason) {
    if (_disposed) return;
    _connectionGeneration++;
    BugReportController.instance.log('控制通道被对端拒绝：$reason');
    _rejectionReason = reason;
    _connected = false;
    final completer = _acceptedCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(StateError(reason));
    }
    _acceptedCompleter = null;
    _detachCurrentSocket();
    _peer = null;
    _buffer.clear();
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    notifyListeners();
  }

  void _handleDisconnect({Object? error, String reason = 'socket closed'}) {
    if (!_connected) return;
    BugReportController.instance.log(
      '控制通道断开：${_peer?.host ?? 'unknown'}:${_peer?.port ?? 0}，'
      '已确认=$_accepted，客户端=$_clientSide，原因=$reason'
      '${error == null ? '' : '，错误=$error'}，自动重连=$_clientSide',
    );
    _cancelHeartbeat();
    if (!_accepted) {
      final completer = _acceptedCompleter;
      if (completer != null && !completer.isCompleted) {
        completer.completeError(StateError('连接已断开'));
      }
      _acceptedCompleter = null;
    }
    _connected = false;
    _detachCurrentSocket();
    _peer = null;
    _buffer.clear();
    final endpoint = _reconnectEndpoint;
    if (_clientSide &&
        _accepted &&
        endpoint != null &&
        !_disposed &&
        _rejectionReason == null) {
      _scheduleReconnect(endpoint);
    }
    notifyListeners();
  }

  void _scheduleReconnect(LanEndpoint endpoint) {
    _reconnectAttempts++;
    final seconds = math.min(10, 1 << (_reconnectAttempts - 1));
    BugReportController.instance.log(
      '控制通道将在 ${seconds}s 后第 $_reconnectAttempts 次重连：'
      '${endpoint.host}:${endpoint.port}',
    );
    _reconnectTimer = Timer(
      Duration(seconds: seconds),
      () => _reconnect(endpoint),
    );
  }

  Future<void> _reconnect(LanEndpoint endpoint) async {
    if (_disposed) return;
    final generation = _connectionGeneration;
    try {
      final socket = await connectLanSocket(
        endpoint.host,
        endpoint.port,
        timeout: reconnectConnectTimeout,
      );
      if (_disposed || generation != _connectionGeneration || _connected) {
        try {
          await socket.close();
        } catch (_) {}
        return;
      }
      _attachSocket(socket, endpoint);
      _connected = true;
      _reconnectAttempts = 0;
      _reconnectTimer = null;
    } catch (error) {
      BugReportController.instance.log('控制会话重连失败：$error');
      if (!_disposed) _scheduleReconnect(endpoint);
    }
    notifyListeners();
  }

  void reconnectNow() {
    if (_disposed ||
        !_clientSide ||
        !_accepted ||
        _connected ||
        _reconnectTimer != null) {
      return;
    }
    final endpoint = _reconnectEndpoint;
    if (endpoint == null) return;
    BugReportController.instance.log('控制通道回前台后立即尝试重连');
    unawaited(_reconnect(endpoint));
  }

  void _startHeartbeat() {
    _cancelHeartbeat();
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) async {
      if (_disposed || !_connected || _socket == null) return;
      final now = DateTime.now();
      if (_peerHeartbeat && now.difference(_lastInboundAt) > heartbeatTimeout) {
        BugReportController.instance.log('控制通道心跳超时，准备断开重连');
        _handleDisconnect();
        return;
      }
      await _sendHeartbeatPing();
    });
  }

  void _cancelHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
  }

  Future<void> _sendHeartbeatPing() async {
    final socket = _socket;
    if (socket == null || !_connected || _disposed) return;
    try {
      socket.add(utf8.encode('${jsonEncode({'type': 'ping'})}\n'));
    } catch (error) {
      BugReportController.instance.log('控制通道心跳发送失败：$error');
      _handleDisconnect();
    }
  }

  Future<void> _sendHeartbeatPong() async {
    final socket = _socket;
    if (socket == null || !_connected || _disposed) return;
    try {
      socket.add(utf8.encode('${jsonEncode({'type': 'pong'})}\n'));
    } catch (_) {
      // 对端已无法接收时，由 Socket 错误事件统一断开。
    }
  }

  void _cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempts = 0;
    _reconnectEndpoint = null;
  }

  Future<String?> _localIPv4() async {
    final addresses = await LanAddressUtils.localInterfaces();
    return LanAddressUtils.preferredAddress(addresses);
  }

  @override
  void dispose() {
    _disposed = true;
    _connectionGeneration++;
    _cancelReconnect();
    _cancelHeartbeat();
    final completer = _acceptedCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.completeError(StateError('会话已释放'));
    }
    _acceptedCompleter = null;
    _detachCurrentSocket();
    _buffer.clear();
    _connected = false;
    _peer = null;
    _rejectionReason = null;
    super.dispose();
  }
}
