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

/// 主控/被控之间的控制事件会话。
///
/// 设计边界：
/// - 控制帧复用配对阶段由 `LanDiscovery` 建立的 TCP Socket，不在本会话重复
///   bind 47821；配对校验仍由上层 `PairController` 负责；
/// - 会话只负责控制事件的序列化、分帧收发与断线状态；真正的原生触摸注入由
///   被控端 Android 无障碍服务承接，Dart 侧通过回调把事件交给原生通道。
///
/// 协议为“JSON 头行 + 换行”，控制帧无二进制载荷：
/// `{"type":"control","action":"down","x":0.5,"y":0.5,"timestampMs":...}\n`
class ControlSession extends ChangeNotifier {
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

  /// 收到主控触控事件后的回调；由被控端页面/控制器注册，转交原生注入通道。
  void Function(ControlEvent event)? onControlEvent;

  ControlSession();

  bool get isConnected => _socket != null && _connected;
  bool get isReconnecting => _reconnectTimer != null;
  bool get isHosting => false;
  bool get isActive => isConnected;

  /// 服务端在关闭连接前给出的明确拒绝原因；客户端不应自动重连。
  String? get rejectionReason => _rejectionReason;

  /// 对端是否通过应用层帧明确表示由用户主动结束。弱网导致的 TCP 关闭
  /// 仍保留自动恢复与同 IP 信任，只有显式结束才应清除信任状态。
  bool get peerEndedManually => _peerEndedManually;

  /// 主控端是否已收到被控端的用户确认。TCP 连接建立只代表网络可达。
  bool get isAccepted => _accepted;

  /// 被控端用户允许连接后发送给主控端的确认帧。
  Future<void> sendConnectionAccepted() async {
    final socket = _socket;
    if (socket == null || !_connected || _disposed) return;
    try {
      // 主控端按换行符切分 JSON 帧；确认帧缺少换行时会一直留在缓冲区，
      // 表现为被控端已点允许、主控端仍等待确认直到超时。
      socket.add(utf8.encode('${jsonEncode({
            'type': 'connection_accepted',
            'heartbeat': true,
          })}\n'));
      await socket.flush();
      BugReportController.instance.log('已发送控制连接确认');
    } catch (error) {
      BugReportController.instance.log('连接确认发送失败：$error');
      _handleDisconnect();
    }
  }

  /// 主控端主动结束时，在关闭 TCP 前通知被控端。被控端据此区分
  /// “用户手动结束”和“弱网短暂中断”，避免同一 IP 再次连接时自动放行。
  Future<void> sendConnectionEnded({String reason = 'user_end'}) async {
    final socket = _socket;
    if (socket == null || !_connected || _disposed) return;
    try {
      socket.add(utf8.encode('${jsonEncode({
            'type': connectionClosedType,
            'reason': reason,
          })}\n'));
      await socket.flush().timeout(const Duration(milliseconds: 500));
      BugReportController.instance.log('已发送控制连接手动结束通知');
    } catch (error) {
      BugReportController.instance.log('控制连接结束通知发送失败：$error');
    }
  }

  LanEndpoint? get localEndpoint => _localEndpoint;
  LanEndpoint? get peer => _peer;

  /// 被控端：登记本机端点；配对 TCP 监听由 `LanDiscovery` 持有。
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

  /// 接入配对阶段已建立的 Socket；被控端由配对监听回调转交，主控端为直连复用。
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

  /// 主控端：连接被控端控制端口；复用配对端点的 TCP 连接。
  Future<void> connect(LanEndpoint endpoint) async {
    if (endpoint.isSelfEndpoint(_localEndpoint)) {
      throw StateError('不能连接自己：本机端点不能作为控制对端');
    }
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
    configureLanSocket(socket);
    _attachSocket(socket, endpoint);
    _connected = true;
    notifyListeners();
    await _acceptedCompleter!.future.timeout(
      acceptanceTimeout,
      onTimeout: () {
        _acceptedCompleter = null;
        // 超时后释放当前 Socket 和订阅，避免底层连接残留到用户下次重试。
        _handleDisconnect();
        throw TimeoutException(acceptanceTimeoutMessage);
      },
    );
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
      if (header['type'] == 'ping') {
        _peerHeartbeat = true;
        unawaited(_sendHeartbeatPong());
        continue;
      }
      if (header['type'] == 'pong') {
        _peerHeartbeat = true;
        continue;
      }

      if (header['type'] == connectionClosedType) {
        final reason = header['reason']?.toString() ?? 'user_end';
        _peerEndedManually = true;
        BugReportController.instance.log('收到主控端手动结束控制连接：$reason');
        _handleDisconnect(reason: 'peer manually ended: $reason');
        return;
      }

      if (header['type'] == ConnectionRejection.type) {
        final reason = ConnectionRejection.reasonFromHeader(header) ??
            ConnectionOfferReasons.rejected;
        _handleExplicitRejection(reason);
        return;
      }

      if (header['type'] == 'connection_accepted') {
        _accepted = true;
        _peerHeartbeat = header['heartbeat'] == true || _peerHeartbeat;
        BugReportController.instance.log('主控端收到控制连接确认');
        final completer = _acceptedCompleter;
        if (completer != null && !completer.isCompleted) completer.complete();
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

  void _handleExplicitRejection(String reason) {
    if (_disposed) return;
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
    try {
      final socket = await connectLanSocket(
        endpoint.host,
        endpoint.port,
        timeout: reconnectConnectTimeout,
      );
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

  /// 回前台或网络恢复时立即尝试重连，不必等待指数退避定时器。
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
