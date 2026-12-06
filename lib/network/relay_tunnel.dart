import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../account/api_client.dart';

/// 一条已经完成中继握手的隧道。
///
/// 中继服务以 WebSocket（wss）承载，服务器只做透明转发：本类在收到
/// `relay_ready` 后把后续字节原样交给 [incoming]，EchoTone 原有的
/// hello / challenge / auth 握手继续在本机与对端之间端到端执行。
class RelayTunnel {
  RelayTunnel._(this._socket, this.role, this.targetDeviceId);

  final WebSocket _socket;
  final String role;
  final String targetDeviceId;

  final BytesBuilder _buffer = BytesBuilder();
  final StreamController<List<int>> _controller =
      StreamController<List<int>>();
  final Completer<String> _readyCompleter = Completer<String>();
  StreamSubscription<dynamic>? _subscription;

  bool _ready = false;
  bool _closed = false;
  String peerDeviceId = '';
  String roomId = '';

  Stream<List<int>> get incoming => _controller.stream;

  Future<String> get ready => _readyCompleter.future;

  bool get isReady => _ready;

  static Future<RelayTunnel> open({
    required String token,
    required String deviceId,
    required String model,
    required String role,
    String? target,
  }) async {
    final client = await ApiClient.instance.createHttpClient();
    final socket = await WebSocket.connect(
      EchoServerConfig.relayUrl,
      customClient: client,
    ).timeout(const Duration(seconds: 20));
    socket.pingInterval = const Duration(seconds: 30);
    final tunnel = RelayTunnel._(socket, role, target ?? deviceId);
    tunnel._start(token, deviceId, model);
    return tunnel;
  }

  void _start(String token, String deviceId, String model) {
    final hello = <String, dynamic>{
      'type': 'relay_hello',
      'token': token,
      'deviceId': deviceId,
      'model': model,
      'platform': Platform.operatingSystem,
      'role': role,
      if (role == 'client') 'target': targetDeviceId,
    };
    // WebSocket 天然分帧，首帧就是完整的一行握手 JSON。
    _socket.add(jsonEncode(hello));
    _subscription = _socket.listen(
      _onMessage,
      onError: (Object error) => _fail('中继连接异常：$error'),
      onDone: () => _fail('中继连接已断开', silentIfClosed: true),
      cancelOnError: false,
    );
  }

  void _onMessage(dynamic event) {
    if (_closed) return;
    final List<int> data;
    if (event is String) {
      data = utf8.encode('$event\n');
    } else if (event is List<int>) {
      data = event;
    } else {
      return;
    }
    _onData(data);
  }

  void _onData(List<int> data) {
    if (_closed) return;
    if (_ready) {
      _controller.add(data);
      return;
    }
    _buffer.add(data);
    var bytes = _buffer.toBytes();
    while (true) {
      final newline = bytes.indexOf(10);
      if (newline < 0) break;
      final line = utf8.decode(bytes.sublist(0, newline), allowMalformed: true);
      bytes = bytes.sublist(newline + 1);
      Map<String, dynamic> message;
      try {
        message = jsonDecode(line) as Map<String, dynamic>;
      } catch (_) {
        _buffer.clear();
        _fail('中继握手响应无法解析');
        return;
      }
      final type = message['type'] as String?;
      if (type == 'relay_ping') {
        continue;
      }
      if (type == 'relay_ready') {
        _ready = true;
        peerDeviceId = message['peer'] as String? ?? '';
        roomId = message['room'] as String? ?? '';
        _buffer.clear();
        if (!_readyCompleter.isCompleted) {
          _readyCompleter.complete(peerDeviceId);
        }
        if (bytes.isNotEmpty) _controller.add(bytes);
        return;
      }
      if (type == 'relay_error') {
        _buffer.clear();
        _fail(_reasonText(message['reason'] as String?));
        return;
      }
      _buffer.clear();
      _fail('中继返回了未知响应');
      return;
    }
    _buffer.clear();
    _buffer.add(bytes);
    if (bytes.length > 64 * 1024) {
      _buffer.clear();
      _fail('中继握手数据异常');
    }
  }

  static String _reasonText(String? reason) {
    switch (reason) {
      case 'unauthorized':
        return '登录状态已失效，请重新登录';
      case 'host_offline':
        return '对方设备不在线或未开启中继';
      case 'busy':
        return '对方正在被其它设备连接，请稍后再试';
      case 'not_your_device':
        return '该设备不在当前账号下';
      case 'device_conflict':
        return '设备已被其它账号绑定';
      case 'missing_target':
        return '缺少目标设备';
      default:
        return '中继服务拒绝了连接';
    }
  }

  void _fail(String message, {bool silentIfClosed = false}) {
    if (_closed) return;
    // 握手完成前被服务端关闭，同样按失败处理，避免调用方一直等待。
    _closed = true;
    if (!_readyCompleter.isCompleted) {
      _readyCompleter.completeError(StateError(message));
    }
    if (!_controller.isClosed) {
      _controller.addError(StateError(message));
      _controller.close();
    }
    unawaited(_subscription?.cancel());
    unawaited(_socket.close().catchError((_) {}));
  }

  void send(List<int> data) {
    if (_closed) return;
    try {
      _socket.add(data);
    } catch (_) {
      _fail('中继连接已断开');
    }
  }

  Future<void> flush() async {
    // WebSocket 写入即发送，无需显式刷新。
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    if (!_readyCompleter.isCompleted) {
      _readyCompleter.completeError(StateError('中继连接已关闭'));
    }
    await _subscription?.cancel();
    if (!_controller.isClosed) {
      await _controller.close();
    }
    try {
      await _socket.close();
    } catch (_) {
      // 已断开时忽略。
    }
  }
}
