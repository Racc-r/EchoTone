import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../core/bug_report.dart';
import '../core/device_info.dart';
import '../core/native_frame_queue.dart';
import '../core/notification_controller.dart';
import '../core/remote_service_controller.dart';
import '../core/wifi_multicast_controller.dart';
import '../account/account_controller.dart';
import '../account/api_client.dart';
import '../remote/screen_frame.dart';
import '../remote/screen_media_controller.dart';
import 'lan_endpoint.dart';
import 'relay_tunnel.dart';
import 'share_message.dart';

/// 局域网聊天与文件传输会话。
///
/// 同一 Wi-Fi 下：一方启动 TCP 监听并通过 UDP 广播端点；另一方发现端点后直连。
/// 协议使用“JSON 头行 + 文件原始字节”的简单分帧，文本与文件消息复用同一条 Socket。
class ShareSession extends ChangeNotifier with WidgetsBindingObserver {
  static const int servicePort = 47831;
  static const int discoveryPort = 47832;

  ServerSocket? _server;
  Socket? _socket;

  /// 跨网络中继隧道。与 [_socket] 二选一，作为当前会话的承载链路。
  RelayTunnel? _tunnel;
  RelayTunnel? _pendingRelayHost;
  String? _relayHostToken;
  bool _relayHostEnabled = false;
  String? _relayTargetDeviceId;
  Timer? _relayRetryTimer;
  RawDatagramSocket? _datagram;
  RawDatagramSocket? _sender;
  Timer? _advertiseTimer;
  Timer? _reconnectTimer;
  StreamSubscription<List<int>>? _socketSubscription;

  static const int _maxMessages = 300;

  final List<LanEndpoint> peers = [];
  final List<ShareMessage> messages = [];
  final List<ScreenFrame> screenFrames = [];
  final ScreenFramePacketizer _framePacketizer = ScreenFramePacketizer();
  final ScreenFrameReassembler _frameReassembler = ScreenFrameReassembler();
  Map<String, dynamic>? _pendingFrameHeader;
  final BytesBuilder _pendingFramePayload = BytesBuilder();
  ScreenMediaController? _mediaController;
  List<InternetAddress>? _cachedBroadcastAddresses;
  LanEndpoint? localEndpoint;
  String status = '尚未开启分享';
  Future<bool> Function(String remoteAddress, String? model)? confirmIncoming;
  final NativeFrameQueue _nativeQueue = NativeFrameQueue();
  final WifiMulticastController _multicast = WifiMulticastController.instance;
  final NotificationController _notification = NotificationController.instance;
  DeviceIdentity? _localIdentity;
  String? _currentPairingCode;
  AppLifecycleState? _lifecycleState;

  bool _authenticated = false;
  bool _authFailed = false;
  int? remoteFrameWidth;
  int? remoteFrameHeight;
  bool _disposed = false;
  String? _pendingNonce;
  String? _pendingMessageId;
  LanEndpoint? _reconnectPeer;
  int _reconnectAttempts = 0;
  Completer<void>? _authCompleter;

  ShareSession() {
    WidgetsBinding.instance.addObserver(this);
    unawaited(startDiscovery());
  }

  final BytesBuilder _buffer = BytesBuilder();
  Map<String, dynamic>? _pendingHeader;
  final BytesBuilder _pendingFile = BytesBuilder();
  Directory? _receivedDirectory;

  bool get isConnected => _socket != null || _tunnel != null;
  bool get isAuthenticated => _authenticated;
  bool get isReconnecting => _reconnectTimer != null;
  bool get isHosting => _server != null;
  bool get isActive => isHosting || isConnected;
  bool get isRelayHostEnabled => _relayHostEnabled;
  bool get isRelaySession => _tunnel != null;
  bool get isRelayHostWaiting => _pendingRelayHost != null;
  String? get relayTargetDeviceId => _relayTargetDeviceId;
  String? get pairingCode => _currentPairingCode;
  static String generatePairingCode() {
    final random = math.Random.secure();
    return List.generate(6, (_) => random.nextInt(10)).join();
  }

  Future<void> startHost({String? pairingCode}) async {
    await startDiscovery();
    final code = (pairingCode?.trim().isNotEmpty ?? false)
        ? pairingCode!.trim()
        : generatePairingCode();
    _server?.close();
    _server = await ServerSocket.bind(InternetAddress.anyIPv4, servicePort);
    final localIp = await _localIPv4();
    final identity = await DeviceInfoController.instance.getIdentity();
    _localIdentity = identity;
    _currentPairingCode = code;
    final endpoint = LanEndpoint(
      host: localIp ?? '0.0.0.0',
      port: _server!.port,
      pairingCode: code,
      model: identity.model,
      deviceId: identity.deviceId,
      androidId: identity.androidId,
      imei: identity.imei,
      isLocal: true,
    );
    localEndpoint = endpoint;
    peers.removeWhere(isSelfEndpoint);
    _resetConnectionFlags();
    unawaited(_closeActiveLink());
    _advertiseTimer?.cancel();
    _advertiseTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      _broadcastEndpoint(endpoint);
    });
    _server!.listen(_onIncomingSocket);
    unawaited(_startBackgroundService());
    status = '监听中，等待局域网设备连接…';
    notifyListeners();
  }

  Future<void> _startBackgroundService() async {
    try {
      await RemoteServiceController.instance.start();
    } catch (error) {
      BugReportController.instance.log('后台分享服务启动失败：$error');
    }
  }

  Future<void> _stopBackgroundService() async {
    try {
      await RemoteServiceController.instance.stop();
    } catch (error) {
      BugReportController.instance.log('后台分享服务停止失败：$error');
    }
  }

  bool isSelfEndpoint(LanEndpoint endpoint) {
    if (endpoint.isLocal) return true;

    final local = localEndpoint;
    if (local != null && _sameHost(endpoint.host, local.host)) return true;

    final identity = _localIdentity;
    if (identity != null && _sameIdentity(identity.androidId, endpoint.androidId)) {
      return true;
    }
    if (identity != null && _sameIdentity(identity.imei, endpoint.imei)) return true;
    if (identity != null && _sameIdentity(identity.deviceId, endpoint.deviceId)) {
      return true;
    }

    final localId = local?.deviceId?.trim();
    final peerId = endpoint.deviceId?.trim();
    return localId != null && localId.isNotEmpty && peerId == localId;
  }

  /// 主控端连接被控端前，只通过双方当前验证码判断是否为同一台本机。
  bool hasSamePairingCode(LanEndpoint endpoint) {
    final localCode = _normalizePairingCode(
      localEndpoint?.pairingCode ?? _currentPairingCode,
    );
    final remoteCode = _normalizePairingCode(endpoint.pairingCode);
    return localCode.isNotEmpty && localCode == remoteCode;
  }

  bool _sameHost(String first, String second) {
    if (_isLoopback(first) || _isLoopback(second)) return true;
    return first.trim() == second.trim();
  }

  bool _isLoopback(String host) {
    final value = host.trim().toLowerCase();
    return value == '127.0.0.1' || value == '::1' || value == 'localhost';
  }

  bool _sameIdentity(String? local, String? remote) {
    final localValue = local?.trim();
    final remoteValue = remote?.trim();
    return localValue != null &&
        localValue.isNotEmpty &&
        localValue == remoteValue;
  }

  String _normalizePairingCode(String? code) {
    if (code == null) return '';
    return code.replaceAll(RegExp(r'\D'), '');
  }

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
      () async {
        try {
          final map = jsonDecode(utf8.decode(datagram.data))
              as Map<String, dynamic>;
          final endpoint = LanEndpoint.fromMap(map);
          if (!endpoint.isValid || isSelfEndpoint(endpoint)) return;
          final isNew = _nativeQueue.isPeerNew(endpoint.host, endpoint.port);
          if (isNew) {
            peers.add(endpoint);
            notifyListeners();
          }
        } catch (_) {
          // 忽略损坏的发现广播。
        }
      }();
    });
  }

  Future<void> connect(LanEndpoint peer) async {
    if (hasSamePairingCode(peer)) {
      throw StateError('不能连接自己：主控端和被控端不能是同一台手机');
    }
    _reconnectPeer = peer;
    _relayTargetDeviceId = null;
    final socket = await Socket.connect(peer.host, peer.port);
    await _attachClientSocket(socket, peer);
    status = '已连接 ${peer.host}:${peer.port}';
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    if (state == AppLifecycleState.resumed && isHosting) {
      unawaited(_reconnectDiscovery());
    }
  }

  Future<void> _reconnectDiscovery() async {
    _cachedBroadcastAddresses = null;
    await startDiscovery(rebind: true);
  }

  /// 只断开当前连接，不关闭本机分享监听。
  Future<void> disconnect() async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempts = 0;
    _relayTargetDeviceId = null;
    await _closeActiveLink();
    _socket = null;
    _resetConnectionFlags();
    status = '已断开连接';
    notifyListeners();
  }

  Future<void> stopHost() async {
    _advertiseTimer?.cancel();
    _advertiseTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _relayRetryTimer?.cancel();
    _relayRetryTimer = null;
    _relayHostEnabled = false;
    _relayHostToken = null;
    _relayTargetDeviceId = null;
    _socketSubscription?.cancel();
    _socketSubscription = null;
    final pending = _pendingRelayHost;
    _pendingRelayHost = null;
    if (pending != null) unawaited(pending.close());
    await _closeActiveLink();
    _socket = null;
    await _server?.close();
    _server = null;
    _datagram?.close();
    _datagram = null;
    _sender?.close();
    _sender = null;
    _resetConnectionFlags();
    peers.clear();
    _nativeQueue.clearPeers();
    localEndpoint = null;
    _currentPairingCode = null;
    _cachedBroadcastAddresses = null;
    messages.clear();
    screenFrames.clear();
    _mediaController = null;
    _clearReceiveBuffer();
    await _stopBackgroundService();
    status = '尚未开启分享';
    notifyListeners();
  }

  Future<void> sendText(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || !isConnected || !_authenticated) return;
    final message = ShareMessage(
      id: _nextId(),
      mine: true,
      time: DateTime.now(),
      type: 'text',
      text: trimmed,
    );
    _appendMessage(message);
    notifyListeners();

    final payload = utf8.encode(
      '${jsonEncode({'type': 'text', 'text': trimmed})}\n',
    );
    _write(payload);
    await _flushActive();
  }

  Future<void> sendFile(File file) async {
    if (!isConnected || !_authenticated) return;
    final length = await file.length();
    final name = file.uri.pathSegments.last;
    final message = ShareMessage(
      id: _nextId(),
      mine: true,
      time: DateTime.now(),
      type: 'file',
      fileName: name,
      fileSize: length,
      localPath: file.path,
      progress: 0,
    );
    _appendMessage(message);
    notifyListeners();

    final header = <String, dynamic>{
      'type': 'file',
      'fileName': name,
      'size': length,
      'messageId': message.id,
    };
    _write(utf8.encode('${jsonEncode(header)}\n'));

    var sentBytes = 0;
    await for (final chunk in file.openRead()) {
      _write(chunk);
      await _flushActive();
      sentBytes += chunk.length;
      final progress = length <= 0 ? 1.0 : sentBytes / length;
      _replaceMessage(message.id, message.copyWith(progress: progress));
      notifyListeners();
    }
  }

  /// 发送一屏编码码流。分片头使用 JSON，分片载荷沿用文件帧的原始二进制格式。
  Future<void> sendScreenFrame(ScreenFrame frame) async {
    if (!isConnected || !_authenticated) return;
    for (final packet in _framePacketizer.split(frame)) {
      _write(utf8.encode('${jsonEncode(packet.toHeader())}\n'));
      _write(packet.payload);
    }
    await _flushActive();
  }

  /// 绑定投屏编解码控制器；收到重组完成的远端帧后交给解码器输出到纹理 Surface。
  void attachMediaController(ScreenMediaController? controller) {
    _mediaController = controller;
    controller?.attachSession(this);
  }

  void _onIncomingSocket(Socket socket) async {
    final remoteAddress = socket.remoteAddress.address;
    final localHost = localEndpoint?.host;
    if (remoteAddress == '127.0.0.1' ||
        remoteAddress == '::1' ||
        (localHost != null && remoteAddress == localHost)) {
      unawaited(socket.close());
      return;
    }
    LanEndpoint? matched;
    for (final peer in peers) {
      if (peer.host == remoteAddress) {
        matched = peer;
        break;
      }
    }
    final allowed =
        await confirmIncoming?.call(remoteAddress, matched?.model) ?? true;
    if (!allowed) {
      unawaited(socket.close());
      return;
    }
    _attachHostSocket(socket);
    status = '等待对端认证…';
    notifyListeners();
  }

  Future<void> _attachClientSocket(Socket socket, LanEndpoint peer) async {
    _socketSubscription?.cancel();
    await _closeActiveLink();
    _socket = socket;
    _tunnel = null;
    _resetConnectionFlags();
    _reconnectPeer = peer;
    _socketSubscription = socket.listen(
      _onSocketData,
      onError: (_) => _handleDisconnect(),
      onDone: _handleDisconnect,
    );
    await _clientHandshake();
    _authenticated = true;
    _reconnectAttempts = 0;
  }

  void _attachHostSocket(Socket socket) {
    _socketSubscription?.cancel();
    unawaited(_closeActiveLink());
    final pending = _pendingRelayHost;
    _pendingRelayHost = null;
    if (pending != null) unawaited(pending.close());
    _socket = socket;
    _tunnel = null;
    _resetConnectionFlags();
    _socketSubscription = socket.listen(
      _onSocketData,
      onError: (_) => _handleDisconnect(),
      onDone: _handleDisconnect,
    );
  }

  Future<void> _clientHandshake() async {
    final identity = _localIdentity;
    final peerCode = _normalizePairingCode(_reconnectPeer?.pairingCode);
    final localCode = _normalizePairingCode(_currentPairingCode);
    final code = peerCode.isNotEmpty ? peerCode : localCode;
    _sendJson(<String, dynamic>{
      'type': 'hello',
      'role': 'client',
      'deviceId': identity?.deviceId,
      'model': identity?.model,
      'pairingCode': code,
    });
    _authCompleter = Completer<void>();
    await _authCompleter!.future.timeout(const Duration(seconds: 15), onTimeout: () {
      throw StateError('对端认证超时，请确认验证码与网络状态');
    });
  }

  void _onSocketData(List<int> data) {
    _buffer.add(data);
    final appended = _drainBuffer();
    if (appended) notifyListeners();
  }

  bool _drainBuffer() {
    final bytes = _buffer.toBytes();
    var offset = 0;
    var appended = false;
    var progressUpdated = false;

    while (offset < bytes.length) {
      if (_pendingFrameHeader != null) {
        final frameTotal =
            (_pendingFrameHeader!['payloadSize'] as num? ?? 0).toInt();
        final frameRemaining = frameTotal - _pendingFramePayload.length;
        if (frameRemaining <= 0) {
          if (_finishPendingFrame()) appended = true;
          continue;
        }
        final frameTake = math.min(frameRemaining, bytes.length - offset);
        _pendingFramePayload.add(bytes.sublist(offset, offset + frameTake));
        offset += frameTake;
        progressUpdated = true;
        if (_pendingFramePayload.length >= frameTotal) {
          if (_finishPendingFrame()) appended = true;
        }
        continue;
      }

      if (_pendingHeader != null) {
        final total = _pendingHeader!['size'] as int? ?? 0;
        final remaining = total - _pendingFile.length;
        if (remaining <= 0) {
          _finishPendingFile();
          continue;
        }
        final take = math.min(remaining, bytes.length - offset);
        _pendingFile.add(bytes.sublist(offset, offset + take));
        offset += take;
        _updatePendingFileProgress();
        progressUpdated = true;
        if (_pendingFile.length >= total) {
          _finishPendingFile();
        }
        continue;
      }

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

      const handshakeTypes = {'hello', 'challenge', 'auth', 'auth_ok', 'auth_fail'};
      if (handshakeTypes.contains(header['type'])) {
        _handleHandshake(header);
        continue;
      }
      if (!_authenticated) continue;

      if (header['type'] == 'text') {
        final message = ShareMessage(
          id: _nextId(),
          mine: false,
          time: DateTime.now(),
          type: 'text',
          text: header['text'] as String? ?? '',
        );
        _appendMessage(message);
        appended = true;
        _notifyReceivedMessage(message);
      } else if (header['type'] == 'file') {
        _pendingHeader = header;
        _pendingFile.clear();
        final messageId = header['messageId'] as String? ?? _nextId();
        _pendingMessageId = messageId;
        final size = (header['size'] as num? ?? 0).toInt();
        final placeholder = ShareMessage(
          id: messageId,
          mine: false,
          time: DateTime.now(),
          type: 'file',
          fileName: header['fileName'] as String?,
          fileSize: size,
          progress: 0,
        );
        _appendMessage(placeholder);
        appended = true;
      } else if (header['type'] == 'frame') {
        final payloadSize = (header['payloadSize'] as num? ?? 0).toInt();
        if (payloadSize == 0) {
          if (_finishFramePacket(header, Uint8List(0))) appended = true;
          continue;
        }
        _pendingFrameHeader = header;
        _pendingFramePayload.clear();
        final frameTake = math.min(payloadSize, bytes.length - offset);
        _pendingFramePayload.add(bytes.sublist(offset, offset + frameTake));
        offset += frameTake;
        progressUpdated = true;
        if (_pendingFramePayload.length >= payloadSize) {
          if (_finishPendingFrame()) appended = true;
        }
      }
    }

    if (offset > 0) {
      final leftover = bytes.sublist(offset);
      _buffer.clear();
      _buffer.add(leftover);
    }
    return appended || progressUpdated;
  }

  void _handleHandshake(Map<String, dynamic> header) {
    switch (header['type']) {
      case 'hello':
        _onHello(header);
      case 'challenge':
        _onChallenge(header);
      case 'auth':
        _onHostAuth(header);
      case 'auth_ok':
        _onAuthOk(header);
      case 'auth_fail':
        _onAuthFail(header);
    }
  }

  void _onHello(Map<String, dynamic> header) {
    final remoteCode = _normalizePairingCode(header['pairingCode'] as String?);
    final hostCode = _normalizePairingCode(_currentPairingCode);
    if (hostCode.isEmpty || remoteCode != hostCode) {
      _failAuth('验证码不匹配');
      return;
    }
    final nonce = _randomNonce();
    _pendingNonce = nonce;
    _sendJson(<String, dynamic>{'type': 'challenge', 'nonce': nonce});
  }

  void _onChallenge(Map<String, dynamic> header) {
    final nonce = header['nonce'] as String? ?? '';
    final peerCode = _normalizePairingCode(_reconnectPeer?.pairingCode);
    final localCode = _normalizePairingCode(_currentPairingCode);
    final code = peerCode.isNotEmpty ? peerCode : localCode;
    final response = authResponse(code, nonce);
    _sendJson(<String, dynamic>{
      'type': 'auth',
      'deviceId': _localIdentity?.deviceId,
      'model': _localIdentity?.model,
      'pairingCode': code,
      'response': response,
    });
  }

  void _onHostAuth(Map<String, dynamic> header) {
    final nonce = _pendingNonce ?? '';
    final hostCode = _normalizePairingCode(_currentPairingCode);
    final remoteCode = _normalizePairingCode(header['pairingCode'] as String?);
    final response = header['response'];
    if (remoteCode != hostCode || response != authResponse(hostCode, nonce)) {
      _failAuth('认证失败');
      return;
    }
    _authenticated = true;
    _sendJson(<String, dynamic>{
      'type': 'auth_ok',
      'deviceId': _localIdentity?.deviceId,
      'model': _localIdentity?.model,
      'pairingCode': hostCode,
    });
    status = '对端已接入 ${_remoteLabel()}';
    notifyListeners();
  }

  void _onAuthOk(Map<String, dynamic> header) {
    final remoteCode = _normalizePairingCode(header['pairingCode'] as String?);
    final expectedCode = _normalizePairingCode(_reconnectPeer?.pairingCode);
    if (expectedCode.isNotEmpty && remoteCode != expectedCode) {
      _failAuth('对端身份校验失败');
      return;
    }
    _authenticated = true;
    final completer = _authCompleter;
    _authCompleter = null;
    completer?.complete();
  }

  void _onAuthFail(Map<String, dynamic> header) {
    _failAuth(header['reason'] as String? ?? '认证失败');
  }

  void _failAuth(String reason) {
    _authFailed = true;
    _authenticated = false;
    _sendJson(<String, dynamic>{'type': 'auth_fail', 'reason': reason});
    final completer = _authCompleter;
    _authCompleter = null;
    completer?.completeError(StateError(reason));
    unawaited(_closeActiveLink());
  }

  static String authResponse(String code, String nonce) {
    final hmac = Hmac(sha256, utf8.encode(code));
    return hmac.convert(utf8.encode(nonce)).toString();
  }

  String _randomNonce() {
    final random = math.Random.secure();
    final bytes = List.generate(16, (_) => random.nextInt(256));
    return bytes.map((byte) => byte.toRadixString(16).padLeft(2, '0')).join();
  }

  void _appendMessage(ShareMessage message) {
    messages.add(message);
    if (messages.length > _maxMessages) {
      messages.removeRange(0, messages.length - _maxMessages);
    }
  }

  void _replaceMessage(String id, ShareMessage message) {
    final index = messages.indexWhere((item) => item.id == id);
    if (index >= 0) messages[index] = message;
  }

  void _updatePendingFileProgress() {
    final messageId = _pendingMessageId;
    final header = _pendingHeader;
    if (messageId == null || header == null) return;
    final total = (header['size'] as num? ?? 0).toInt();
    final received = _pendingFile.length;
    final progress = total <= 0 ? 1.0 : received / total;
    final index = messages.indexWhere((item) => item.id == messageId);
    if (index >= 0) {
      messages[index] = messages[index].copyWith(progress: progress);
    }
  }

  bool _finishPendingFrame() {
    final header = _pendingFrameHeader;
    final payload = _pendingFramePayload.toBytes();
    _pendingFrameHeader = null;
    _pendingFramePayload.clear();
    return _finishFramePacket(header, payload);
  }

  bool _finishFramePacket(
      Map<String, dynamic>? header, Uint8List payload) {
    if (header == null) return false;
    final packet = ScreenFramePacket(
      sequence: (header['sequence'] as num? ?? 0).toInt(),
      partIndex: (header['partIndex'] as num? ?? 0).toInt(),
      partCount: (header['partCount'] as num? ?? 1).toInt(),
      width: (header['width'] as num? ?? 0).toInt(),
      height: (header['height'] as num? ?? 0).toInt(),
      codec: codecFromWire(header['codec'] as String?),
      payload: payload,
    );
    final nativeFrame = _nativeQueue.reassemblePacket(packet);
    final frame = nativeFrame ?? _frameReassembler.add(packet);
    if (frame != null) {
      // Rust 有界队列承担解码前缓冲；满员时在原生侧丢弃最旧帧。
      _nativeQueue.enqueueFrame(frame);
      screenFrames.add(frame);
      if (screenFrames.length > 120) {
        screenFrames.removeRange(0, screenFrames.length - 120);
      }
      if (frame.width > 0) remoteFrameWidth = frame.width;
      if (frame.height > 0) remoteFrameHeight = frame.height;
      _mediaController?.decodeFrame(frame);
      return true;
    }
    return false;
  }

  Future<void> _finishPendingFile() async {
    final header = _pendingHeader;
    final fileBytes = _pendingFile.toBytes();
    final messageId = _pendingMessageId;
    _pendingHeader = null;
    _pendingFile.clear();
    _pendingMessageId = null;
    if (header == null) return;

    _receivedDirectory ??= Directory(
      '${(await getApplicationDocumentsDirectory()).path}/received_share',
    );
    await _receivedDirectory!.create(recursive: true);
    final safeName = (header['fileName'] as String? ?? 'received.bin')
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    final savedFile = File(
      '${_receivedDirectory!.path}/${DateTime.now().millisecondsSinceEpoch}_$safeName',
    );
    await savedFile.writeAsBytes(fileBytes);

    final completed = ShareMessage(
      id: messageId ?? _nextId(),
      mine: false,
      time: DateTime.now(),
      type: 'file',
      fileName: header['fileName'] as String?,
      fileSize: fileBytes.length,
      localPath: savedFile.path,
      progress: 1,
    );
    final index = messages.indexWhere((item) => item.id == completed.id);
    if (index >= 0) {
      messages[index] = completed;
    } else {
      _appendMessage(completed);
    }
    _notifyReceivedMessage(completed);
    notifyListeners();
  }

  void _handleDisconnect() {
    final wasAuthenticated = _authenticated;
    _socketSubscription?.cancel();
    unawaited(_closeActiveLink());
    _socket = null;
    _tunnel = null;
    _clearReceiveBuffer();

    final peer = _reconnectPeer;
    if (wasAuthenticated && peer != null && !_authFailed && _relayHostEnabled) {
      // 被控端的中继房间需要重新建立，等待下一次跨网连接。
      _scheduleRelayHostRetry();
    }
    if (wasAuthenticated && peer != null && !_authFailed) {
      _reconnectAttempts++;
      final seconds = math.min(10, 1 << (_reconnectAttempts - 1));
      _reconnectTimer = Timer(
        Duration(seconds: seconds),
        () => _reconnect(peer),
      );
      status = '连接已断开，正在重连…';
    } else {
      status = _authFailed ? '认证失败，连接已断开' : '连接已断开';
    }
    notifyListeners();
  }

  Future<void> _reconnect(LanEndpoint peer) async {
    if (_disposed) return;
    final relayTarget = _relayTargetDeviceId;
    if (relayTarget != null) {
      await _reconnectRelay(peer, relayTarget);
      return;
    }
    try {
      final socket = await Socket.connect(peer.host, peer.port);
      await _attachClientSocket(socket, peer);
      _reconnectAttempts = 0;
      _reconnectTimer = null;
      status = '重连成功 ${peer.host}:${peer.port}';
    } catch (_) {
      _reconnectAttempts++;
      final seconds = math.min(10, 1 << (_reconnectAttempts - 1));
      _reconnectTimer = Timer(
        Duration(seconds: seconds),
        () => _reconnect(peer),
      );
      status = '连接已断开，正在重连…';
    }
    notifyListeners();
  }

  void _resetConnectionFlags() {
    _authenticated = false;
    _authFailed = false;
    _pendingNonce = null;
    final completer = _authCompleter;
    _authCompleter = null;
    completer?.completeError(StateError('会话已重置'));
  }

  void _clearReceiveBuffer() {
    _buffer.clear();
    _pendingHeader = null;
    _pendingFile.clear();
    _pendingMessageId = null;
    _pendingFrameHeader = null;
    _pendingFramePayload.clear();
    _frameReassembler.reset();
    _nativeQueue.resetReassembler();
    _nativeQueue.clearFrameQueue();
  }

  Future<void> _broadcastEndpoint(LanEndpoint endpoint) async {
    final sender = _sender ?? _datagram;
    if (sender == null) return;
    final payload = utf8.encode(jsonEncode(endpoint.toMap()));
    final targets = await _broadcastAddresses();
    for (final target in targets) {
      try {
        sender.send(payload, target, discoveryPort);
      } on SocketException catch (error) {
        // 后台返回后系统可能回收 UDP socket；广播失败不阻断 TCP 会话，恢复前台时会重新绑定。
        BugReportController.instance.log('UDP 广播失败：$error');
      }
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
          final octets = address.address.split('.').map(int.parse).toList();
          final broadcast =
              '${octets[0]}.${octets[1]}.${octets[2]}.255';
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

  void _sendJson(Map<String, dynamic> payload) {
    _write(utf8.encode('${jsonEncode(payload)}\n'));
  }

  void _write(List<int> bytes) {
    final tunnel = _tunnel;
    if (tunnel != null) {
      tunnel.send(bytes);
      return;
    }
    _socket?.add(bytes);
  }

  Future<void> _flushActive() async {
    final tunnel = _tunnel;
    if (tunnel != null) {
      await tunnel.flush();
      return;
    }
    await _socket?.flush();
  }

  Future<void> _closeActiveLink() async {
    final tunnel = _tunnel;
    _tunnel = null;
    if (tunnel != null) {
      await tunnel.close();
    }
    try {
      await _socket?.close();
    } catch (_) {}
    _socket = null;
  }

  String _remoteLabel() {
    final tunnel = _tunnel;
    if (tunnel != null) {
      final peer = tunnel.peerDeviceId;
      return peer.isEmpty ? '跨网设备' : '跨网设备 ${peer.length > 8 ? peer.substring(0, 8) : peer}';
    }
    return _socket?.remoteAddress.address ?? '局域网设备';
  }

  void _notifyReceivedMessage(ShareMessage message) {
    if (message.mine) return;
    if (_lifecycleState == AppLifecycleState.resumed) return;

    final peer = _remoteLabel();
    final preview = _messagePreview(message);
    unawaited(
      _notification.showShareMessage(peer: peer, preview: preview),
    );
  }

  String _messagePreview(ShareMessage message) {
    if (message.isFile) {
      return '收到文件：${message.fileName ?? '未知文件'}';
    }
    final text = message.text?.trim() ?? '';
    if (text.length <= 60) return text.isEmpty ? '收到一条消息' : text;
    return '${text.substring(0, 60)}…';
  }

  String _nextId() {
    final nativeId = _nativeQueue.nextNativeMessageId();
    if (nativeId > 0) return 'rust-$nativeId';
    return '${DateTime.now().microsecondsSinceEpoch}-${math.Random().nextInt(100000)}';
  }

  // ---------------------------------------------------------------------------
  // 跨网络中继
  // ---------------------------------------------------------------------------

  /// 被控端开启中继房间：登录后把本机设备挂到中继服务器，等待同账号设备接入。
  Future<void> enableRelayHost({required String token}) async {
    _relayHostToken = token;
    if (_relayHostEnabled) {
      if (_pendingRelayHost == null && _tunnel == null) {
        unawaited(_openRelayHost());
      }
      return;
    }
    _relayHostEnabled = true;
    await _openRelayHost();
  }

  Future<void> disableRelayHost() async {
    _relayHostEnabled = false;
    _relayRetryTimer?.cancel();
    _relayRetryTimer = null;
    final pending = _pendingRelayHost;
    _pendingRelayHost = null;
    if (pending != null) await pending.close();
  }

  Future<void> _openRelayHost() async {
    if (!_relayHostEnabled || _disposed) return;
    if (_tunnel != null || _pendingRelayHost != null) return;
    final token = _relayHostToken ?? AccountController.instance.token;
    if (token == null) return;
    RelayTunnel? tunnel;
    try {
      final identity = await AccountController.instance.identity();
      tunnel = await RelayTunnel.open(
        token: token,
        deviceId: identity.deviceId,
        model: identity.model,
        role: 'host',
      );
      if (!_relayHostEnabled) {
        await tunnel.close();
        return;
      }
      _pendingRelayHost = tunnel;
      status = '中继已就绪，等待跨网设备接入…';
      notifyListeners();
      await tunnel.ready;
      if (identical(_pendingRelayHost, tunnel)) _pendingRelayHost = null;
      if (!_relayHostEnabled) {
        await tunnel.close();
        return;
      }
      if (_tunnel != null || _socket != null) {
        await tunnel.close();
        _scheduleRelayHostRetry();
        return;
      }
      _attachTunnelHost(tunnel);
      status = '跨网设备已接入，等待验证码认证…';
      notifyListeners();
    } catch (error) {
      if (identical(_pendingRelayHost, tunnel)) _pendingRelayHost = null;
      if (_relayHostEnabled && !_disposed) {
        status = '中继暂不可用：$error';
        notifyListeners();
        _scheduleRelayHostRetry();
      }
    }
  }

  void _scheduleRelayHostRetry() {
    if (!_relayHostEnabled || _disposed) return;
    _relayRetryTimer?.cancel();
    _relayRetryTimer = Timer(const Duration(seconds: 3), () {
      unawaited(_openRelayHost());
    });
  }

  void _attachTunnelHost(RelayTunnel tunnel) {
    _socketSubscription?.cancel();
    _socket = null;
    _tunnel = tunnel;
    _relayTargetDeviceId = null;
    _resetConnectionFlags();
    _socketSubscription = tunnel.incoming.listen(
      _onSocketData,
      onError: (_) => _handleDisconnect(),
      onDone: _handleDisconnect,
    );
  }

  /// 主控端通过中继连接同账号设备；验证码仍然只在本机与对端之间校验。
  Future<void> connectRelayDevice({
    required String targetDeviceId,
    required String pairingCode,
    required String label,
    required String model,
  }) async {
    final token = AccountController.instance.token;
    if (token == null) {
      throw StateError('请先在“我的”页登录账号');
    }
    final tunnel = await _openClientTunnel(targetDeviceId);
    final peer = LanEndpoint(
      host: EchoServerConfig.sniHost,
      port: EchoServerConfig.port,
      pairingCode: pairingCode,
      model: model,
      deviceId: targetDeviceId,
    );
    _reconnectPeer = peer;
    _relayTargetDeviceId = targetDeviceId;
    _socketSubscription?.cancel();
    await _closeActiveLink();
    _tunnel = tunnel;
    _resetConnectionFlags();
    _socketSubscription = tunnel.incoming.listen(
      _onSocketData,
      onError: (_) => _handleDisconnect(),
      onDone: _handleDisconnect,
    );
    await _clientHandshake();
    _authenticated = true;
    _reconnectAttempts = 0;
    status = '已通过中继连接 $label';
    notifyListeners();
  }

  Future<RelayTunnel> _openClientTunnel(String targetDeviceId) async {
    final token = AccountController.instance.token;
    if (token == null) throw StateError('请先在“我的”页登录账号');
    final identity = await AccountController.instance.identity();
    final tunnel = await RelayTunnel.open(
      token: token,
      deviceId: identity.deviceId,
      model: identity.model,
      role: 'client',
      target: targetDeviceId,
    );
    await tunnel.ready.timeout(
      const Duration(seconds: 20),
      onTimeout: () => throw StateError('中继配对超时'),
    );
    return tunnel;
  }

  Future<void> _reconnectRelay(LanEndpoint peer, String targetDeviceId) async {
    try {
      final tunnel = await _openClientTunnel(targetDeviceId);
      _tunnel = tunnel;
      _socketSubscription?.cancel();
      _resetConnectionFlags();
      _socketSubscription = tunnel.incoming.listen(
        _onSocketData,
        onError: (_) => _handleDisconnect(),
        onDone: _handleDisconnect,
      );
      await _clientHandshake();
      _authenticated = true;
      _reconnectAttempts = 0;
      _reconnectTimer = null;
      status = '中继重连成功';
    } catch (_) {
      _reconnectAttempts++;
      final seconds = math.min(10, 1 << (_reconnectAttempts - 1));
      _reconnectTimer = Timer(
        Duration(seconds: seconds),
        () => _reconnectRelay(peer, targetDeviceId),
      );
      status = '中继连接已断开，正在重连…';
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    WidgetsBinding.instance.removeObserver(this);
    _advertiseTimer?.cancel();
    _reconnectTimer?.cancel();
    _socketSubscription?.cancel();
    _socket?.close();
    unawaited(_pendingRelayHost?.close());
    unawaited(_tunnel?.close());
    _server?.close();
    _datagram?.close();
    _sender?.close();
    _sender = null;
    _cachedBroadcastAddresses = null;
    peers.clear();
    messages.clear();
    unawaited(_multicast.release());
    unawaited(_stopBackgroundService());
    super.dispose();
  }
}
