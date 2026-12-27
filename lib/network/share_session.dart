import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../core/bug_report.dart';
import '../core/device_info.dart';
import '../core/native_frame_queue.dart';
import '../core/notification_controller.dart';
import '../core/remote_service_controller.dart';
import '../core/wifi_multicast_controller.dart';
import '../remote/screen_frame.dart';
import '../remote/screen_media_controller.dart';
import 'lan_addresses.dart';
import 'lan_endpoint.dart';
import 'lan_network_monitor.dart';
import 'lan_socket_helpers.dart';
import 'share_message.dart';

/// 被控端屏幕采集状态；用于主控端在停止采集后释放解码器并禁用操控。
enum ScreenCaptureState {
  unknown,
  active,
  stopped,
}

/// 局域网聊天与文件传输会话。
///
/// 同一 Wi-Fi 下：一方启动 TCP 监听并通过 UDP 广播端点；另一方发现端点后直连。
/// 协议使用“JSON 头行 + 文件原始字节”的简单分帧，文本与文件消息复用同一条 Socket。
class ShareSession extends ChangeNotifier with WidgetsBindingObserver {
  static const int servicePort = 47831;
  static const int discoveryPort = 47832;
  static const Duration reconnectConnectTimeout = Duration(seconds: 5);
  static const Duration heartbeatInterval = Duration(seconds: 5);
  static const Duration heartbeatTimeout = Duration(seconds: 30);
  static const int _maxScreenFrameSendQueue = 2;
  static const int _maxControlHeaderBytes = 1024 * 1024;
  static const int _maxFramePayloadBytes = 1024 * 1024;

  ServerSocket? _server;
  Socket? _socket;
  RawDatagramSocket? _datagram;
  StreamSubscription<RawSocketEvent>? _datagramSubscription;
  RawDatagramSocket? _sender;
  Timer? _advertiseTimer;
  Timer? _reconnectTimer;
  Timer? _discoveryRebindTimer;
  Timer? _heartbeatTimer;
  LanNetworkMonitor? _networkMonitor;
  StreamSubscription<List<int>>? _socketSubscription;

  static const int _maxMessages = 300;
  static const Duration _peerStaleAfter = Duration(seconds: 6);

  final List<LanEndpoint> peers = [];
  final Map<String, DateTime> _peerSeenAt = {};
  Timer? _peerExpiryTimer;
  final List<ShareMessage> messages = [];
  final ScreenFramePacketizer _framePacketizer = ScreenFramePacketizer();
  final ScreenFrameReassembler _frameReassembler = ScreenFrameReassembler();
  Future<void>? _screenFrameSendChain;
  int _screenFrameQueuedCount = 0;
  Map<String, dynamic>? _pendingFrameHeader;
  final BytesBuilder _pendingFramePayload = BytesBuilder();
  ScreenMediaController? _mediaController;
  List<InternetAddress>? _cachedBroadcastAddresses;
  LanEndpoint? localEndpoint;
  String status = '尚未开启分享';
  Future<bool> Function(LanEndpoint endpoint)? confirmIncoming;

  /// 分享通道完成对端身份登记并建立连接后通知上层，用于本地连接历史。
  void Function(LanEndpoint peer, {required bool incoming})? onPeerConnected;

  /// 收到对端屏幕采集开始/停止状态时通知上层。
  void Function(
    bool active,
    String reason, {
    int? width,
    int? height,
  })? onScreenCaptureStateChanged;

  /// 主控端解码积压或花屏时，请求被控端立即产生关键帧。
  void Function()? onScreenKeyframeRequested;

  /// 仅用于用户主动打开的临时投屏通道；异常断开时交给上层决定是否在前台恢复。
  void Function()? onScreenChannelDisconnected;

  final ValueNotifier<ScreenCaptureState> captureState =
      ValueNotifier<ScreenCaptureState>(ScreenCaptureState.unknown);

  /// 控制配对已完成时，自动接受同机控制通道配套的视频/文件通道，
  /// 避免主控端连接后还要再到分享页确认一次。
  bool autoAcceptIncoming = false;

  /// 仅允许已通过控制确认的同一 IP 自动接入投屏/文件通道。
  String? trustedIncomingHost;

  /// 投屏通道等临时会话可关闭断线自动重连，避免退后台后向对端重复发起连接。
  bool autoReconnect = true;

  /// 当前 Socket 是否服务于用户正在查看的投屏通道；用于区分主动关闭与异常断线。
  bool screenChannelWanted = false;
  final NativeFrameQueue _nativeQueue = NativeFrameQueue();
  final WifiMulticastController _multicast = WifiMulticastController.instance;
  final NotificationController _notification = NotificationController.instance;
  DeviceIdentity? _localIdentity;
  AppLifecycleState? _lifecycleState;

  bool _authenticated = false;
  bool _disconnectHandled = false;
  bool _disposed = false;
  bool _sendingFile = false;
  bool _manualHostStopped = false;
  bool _backgrounded = false;
  bool _processDetached = false;
  Future<void>? _activeFileSend;
  Future<void>? _activeReceiveWrite;
  bool _peerHeartbeat = false;
  DateTime _lastInboundAt = DateTime.now();
  String? _pendingMessageId;
  LanEndpoint? _reconnectPeer;
  int _reconnectAttempts = 0;
  int _discoveryRetryAttempts = 0;
  bool _discoveryWanted = false;

  ShareSession() {
    WidgetsBinding.instance.addObserver(this);
  }

  @visibleForTesting
  void debugSetReceivedDirectory(Directory directory) {
    _receivedDirectory = directory;
  }

  final BytesBuilder _buffer = BytesBuilder();
  Map<String, dynamic>? _pendingHeader;
  RandomAccessFile? _pendingFileHandle;
  File? _pendingFileTarget;
  int _pendingFileReceived = 0;
  Directory? _receivedDirectory;

  bool get isConnected => _socket != null;
  bool get isAuthenticated => _authenticated;
  String? get connectedHost => _safeRemoteAddress(_socket);
  bool get isReconnecting => _reconnectTimer != null;
  bool get isHosting => _server != null;
  bool get isActive => isHosting || isConnected;

  bool get _isBackgroundLifecycle {
    final state = _lifecycleState;
    return state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden ||
        state == AppLifecycleState.detached;
  }

  bool get _canAutoReconnect =>
      autoReconnect &&
      !_manualHostStopped &&
      !_processDetached &&
      !_backgrounded &&
      !_isBackgroundLifecycle;

  Future<void> _ensureReceivedDirectory() async {
    if (_receivedDirectory != null) return;
    try {
      final documents = await getApplicationDocumentsDirectory();
      _receivedDirectory =
          Directory('${documents.path}/received_share');
    } catch (error) {
      BugReportController.instance.log('初始化接收文件目录失败：$error');
    }
  }

  Future<void> startHost({String? nickname}) async {
    _manualHostStopped = false;
    _processDetached = false;
    await _ensureReceivedDirectory();
    await startDiscovery();
    _server?.close();
    _server = await ServerSocket.bind(InternetAddress.anyIPv4, servicePort);
    final localInterfaces = await LanAddressUtils.localInterfaces();
    final localIp = LanAddressUtils.preferredAddress(localInterfaces);
    final localHosts =
        localInterfaces.map((item) => item.address).toList(growable: false);
    final identity = await DeviceInfoController.instance.getIdentity();
    _localIdentity = identity;
    final endpoint = LanEndpoint(
      host: localIp ?? '0.0.0.0',
      hosts: localHosts,
      port: _server!.port,
      model: identity.model,
      nickname: nickname?.trim(),
      deviceId: identity.deviceId,
      androidId: identity.androidId,
      imei: identity.imei,
      isLocal: true,
    );
    localEndpoint = endpoint;
    _networkMonitor?.stop();
    _networkMonitor = LanNetworkMonitor(_handleLocalAddressesChanged);
    unawaited(_networkMonitor!.start());
    peers.removeWhere(isSelfEndpoint);
    _resetConnectionFlags();
    _advertiseTimer?.cancel();
    _advertiseTimer = Timer.periodic(const Duration(seconds: 2), (_) {
      final current = localEndpoint;
      if (current != null) unawaited(_broadcastEndpoint(current));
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
    if (identity != null &&
        _sameIdentity(identity.androidId, endpoint.androidId)) {
      return true;
    }
    if (identity != null && _sameIdentity(identity.imei, endpoint.imei)) {
      return true;
    }
    if (identity != null &&
        _sameIdentity(identity.deviceId, endpoint.deviceId)) {
      return true;
    }

    final localId = local?.deviceId?.trim();
    final peerId = endpoint.deviceId?.trim();
    return localId != null && localId.isNotEmpty && peerId == localId;
  }

  /// 分享连接只按局域网 IP:端口与本机身份识别；连接前先排除本机端点。
  bool isSelfPeer(LanEndpoint endpoint) => isSelfEndpoint(endpoint);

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

  Future<void> startDiscovery({bool rebind = false}) async {
    _discoveryWanted = true;
    if (rebind) {
      await _closeDiscoveryDatagram();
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
      BugReportController.instance.log('分享发现 UDP 监听失败：$error');
      _scheduleDiscoveryRebind();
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
    _discoveryRetryAttempts = 0;
    _discoveryRebindTimer?.cancel();
    _discoveryRebindTimer = null;
    _startPeerExpiryTimer();
    _datagramSubscription = _datagram!.listen(
      (event) {
        if (event != RawSocketEvent.read) return;
        final datagram = _datagram?.receive();
        if (datagram == null) return;
        () async {
          try {
            final map =
                jsonDecode(utf8.decode(datagram.data)) as Map<String, dynamic>;
            final endpoint = LanEndpoint.fromMap(map);
            if (!endpoint.isValid || isSelfEndpoint(endpoint)) return;
            _upsertDiscoveredPeer(endpoint);
          } catch (_) {
            // 忽略损坏的发现广播。
          }
        }();
      },
      onError: (Object error) {
        BugReportController.instance.log('分享发现 UDP 监听异常：$error');
        unawaited(_rebuildDiscoveryAfterFailure());
      },
      onDone: () {
        if (!_discoveryWanted) return;
        BugReportController.instance.log('分享发现 UDP Socket 已关闭，将自动重建');
        unawaited(_rebuildDiscoveryAfterFailure());
      },
    );
  }

  Future<void> _closeDiscoveryDatagram() async {
    final socket = _datagram;
    final subscription = _datagramSubscription;
    _datagram = null;
    _datagramSubscription = null;
    try {
      await subscription?.cancel();
    } catch (_) {
      // 事件流已关闭时忽略取消异常。
    }
    try {
      socket?.close();
    } catch (_) {
      // 关闭失败不影响下一轮重新绑定。
    }
  }

  Future<void> _rebuildDiscoveryAfterFailure() async {
    await _closeDiscoveryDatagram();
    _scheduleDiscoveryRebind();
  }

  void _scheduleDiscoveryRebind() {
    if (!_discoveryWanted || _discoveryRebindTimer != null) return;
    final delaySeconds = [1, 2, 4, 8, 10][_discoveryRetryAttempts.clamp(0, 4)];
    _discoveryRetryAttempts++;
    BugReportController.instance.log(
      '分享发现将在 ${delaySeconds}s 后重建 UDP 监听',
    );
    _discoveryRebindTimer = Timer(Duration(seconds: delaySeconds), () async {
      _discoveryRebindTimer = null;
      if (!_discoveryWanted) return;
      await startDiscovery(rebind: true);
    });
  }

  void _handleLocalAddressesChanged(List<String> addresses) {
    if (addresses.isEmpty) return;
    _cachedBroadcastAddresses = null;
    final current = localEndpoint;
    if (current == null) return;
    final updated = current.copyWith(
      host: addresses.first,
      hosts: addresses,
    );
    localEndpoint = updated;
    BugReportController.instance.log(
      '分享本机地址变化，广播端点更新为 ${updated.host}',
    );
    unawaited(_broadcastEndpoint(updated));
  }

  String _peerKey(LanEndpoint peer) => '${peer.host}:${peer.port}';

  void _removePeerByHost(String host) {
    peers.removeWhere((peer) => peer.host == host);
    _peerSeenAt.removeWhere((key, _) => key.startsWith('$host:'));
  }

  bool _samePeerIdentity(LanEndpoint a, LanEndpoint b) {
    return a.host == b.host &&
        a.port == b.port &&
        (a.deviceId == null ||
            a.deviceId!.isEmpty ||
            b.deviceId == null ||
            b.deviceId!.isEmpty ||
            a.deviceId == b.deviceId);
  }

  void _upsertDiscoveredPeer(LanEndpoint endpoint) {
    final now = DateTime.now();
    final key = _peerKey(endpoint);
    final index = peers.indexWhere((peer) => _samePeerIdentity(peer, endpoint));
    if (index >= 0) {
      peers[index] = endpoint;
    } else {
      peers.add(endpoint);
    }
    _peerSeenAt[key] = now;
    notifyListeners();
  }

  void _startPeerExpiryTimer() {
    _peerExpiryTimer ??= Timer.periodic(
      const Duration(seconds: 1),
      (_) => _pruneStalePeers(),
    );
  }

  void _pruneStalePeers() {
    if (_peerSeenAt.isEmpty) return;
    final now = DateTime.now();
    final staleKeys = _peerSeenAt.entries
        .where((entry) => now.difference(entry.value) > _peerStaleAfter)
        .map((entry) => entry.key)
        .toSet();
    if (staleKeys.isEmpty) return;

    // 已建立的控制/分享连接不因为广播暂时丢失而从列表消失；
    // 真正断连时由 socket done/error 立即移除。
    final connectedHost = _safeRemoteAddress(_socket);
    final removed = peers.where((peer) {
      if (peer.host == connectedHost) return false;
      return staleKeys.contains(_peerKey(peer)) ||
          !_peerSeenAt.containsKey(_peerKey(peer));
    }).toList();
    if (removed.isEmpty) return;

    for (final peer in removed) {
      peers.remove(peer);
      _peerSeenAt.remove(_peerKey(peer));
    }
    notifyListeners();
  }

  @visibleForTesting
  void debugMarkPeerSeen(LanEndpoint peer, DateTime seenAt) {
    _peerSeenAt[_peerKey(peer)] = seenAt;
  }

  @visibleForTesting
  void debugPruneStalePeers() => _pruneStalePeers();

  @visibleForTesting
  String? debugSafeRemoteAddress(Socket? socket) => _safeRemoteAddress(socket);

  Future<void> connect(
    LanEndpoint peer, {
    bool autoReconnect = true,
  }) async {
    if (isSelfPeer(peer)) {
      throw StateError('不能连接自己：本机端点不能作为分享对端');
    }
    this.autoReconnect = autoReconnect;
    if (autoReconnect) {
      _manualHostStopped = false;
    }
    _reconnectPeer = peer;
    await _ensureReceivedDirectory();
    final socket = await connectLanSocket(
      peer.host,
      peer.port,
      timeout: reconnectConnectTimeout,
    );
    await _attachClientSocket(socket, peer);
    status = '已连接 ${peer.host}:${peer.port}';
    notifyListeners();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _lifecycleState = state;
    switch (state) {
      case AppLifecycleState.resumed:
        _backgrounded = false;
        if (isHosting) {
          unawaited(_reconnectDiscovery());
        }
        break;
      case AppLifecycleState.paused:
      case AppLifecycleState.hidden:
        _backgrounded = true;
        _cancelReconnectTimer();
        break;
      case AppLifecycleState.detached:
        _backgrounded = true;
        _processDetached = true;
        _cancelReconnectTimer();
        break;
      case AppLifecycleState.inactive:
        break;
    }
  }

  void _cancelReconnectTimer() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
  }

  Future<void> _reconnectDiscovery() async {
    _cachedBroadcastAddresses = null;
    await startDiscovery(rebind: true);
  }

  Future<void> stopHost() async {
    _manualHostStopped = true;
    _discoveryWanted = false;
    _advertiseTimer?.cancel();
    _advertiseTimer = null;
    _cancelReconnectTimer();
    _reconnectPeer = null;
    _discoveryRebindTimer?.cancel();
    _discoveryRebindTimer = null;
    _networkMonitor?.stop();
    _networkMonitor = null;
    _cancelHeartbeat();
    _peerExpiryTimer?.cancel();
    _peerExpiryTimer = null;
    final socket = _socket;
    final subscription = _socketSubscription;
    _socket = null;
    _socketSubscription = null;
    await _closeSocket(socket, subscription);
    await _server?.close();
    _server = null;
    await _closeDiscoveryDatagram();
    _sender?.close();
    _sender = null;
    await _waitForActiveFileIo();
    await _cleanupShareCacheFiles();
    autoReconnect = true;
    screenChannelWanted = false;
    _resetConnectionFlags();
    captureState.value = ScreenCaptureState.unknown;
    clearScreenFrames();
    peers.clear();
    _peerSeenAt.clear();
    _nativeQueue.clearPeers();
    localEndpoint = null;
    _cachedBroadcastAddresses = null;
    messages.clear();
    _mediaController = null;
    _clearReceiveBuffer();
    await _stopBackgroundService();
    status = '尚未开启分享';
    notifyListeners();
  }

  /// 主动断开当前分享连接，但保留主机监听、聊天记录和已接收文件。
  Future<void> disconnect() async {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _cancelHeartbeat();
    _reconnectAttempts = 0;
    _reconnectPeer = null;
    screenChannelWanted = false;
    final socket = _socket;
    final subscription = _socketSubscription;
    _socket = null;
    _socketSubscription = null;
    await _closeSocket(socket, subscription);
    _clearReceiveBuffer();
    _resetConnectionFlags();
    captureState.value = ScreenCaptureState.unknown;
    clearScreenFrames();
    status = '连接已断开';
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
    _socket?.add(payload);
    await _socket?.flush();
  }

  Future<void> sendFile(File file) {
    final future = _sendFileBody(file);
    _activeFileSend = future;
    unawaited(
      future.whenComplete(() {
        if (identical(_activeFileSend, future)) {
          _activeFileSend = null;
        }
      }),
    );
    return future;
  }

  Future<void> _sendFileBody(File file) async {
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
    _socket?.add(utf8.encode('${jsonEncode(header)}\n'));

    var sentBytes = 0;
    _sendingFile = true;
    try {
      await for (final chunk in file.openRead()) {
        _socket?.add(chunk);
        await _socket?.flush();
        sentBytes += chunk.length;
        final progress = length <= 0 ? 1.0 : sentBytes / length;
        _replaceMessage(message.id, message.copyWith(progress: progress));
        notifyListeners();
      }
    } finally {
      _sendingFile = false;
    }
  }

  /// 记录被本地审核拦截的文件消息；远程审核由后端服务执行。
  void rejectFile(String name, int size, String reason) {
    final message = ShareMessage(
      id: _nextId(),
      mine: true,
      time: DateTime.now(),
      type: 'file',
      fileName: name,
      fileSize: size,
      blocked: true,
      violationReason: reason,
      progress: 1,
    );
    _appendMessage(message);
    notifyListeners();
  }

  /// 发送一屏编码码流。分片头使用 JSON，分片载荷沿用文件帧的原始二进制格式。
  ///
  /// 实时画面只保留极短的发送队列：弱网下若上一帧尚未 flush 完，直接丢弃新的
  /// P 帧并请求关键帧，避免视频数据在 TCP 发送缓冲中无限堆积，把心跳和控制
  /// 消息堵在后面，最终表现为投屏时突然心跳超时断开。
  Future<void> sendScreenFrame(ScreenFrame frame) {
    final socket = _socket;
    if (!isConnected || !_authenticated || socket == null) {
      return Future<void>.value();
    }
    if (!frame.codecConfig &&
        _screenFrameQueuedCount >= _maxScreenFrameSendQueue) {
      // 发送侧是被控端时，让本地编码器立刻补 IDR；主控端没有编码器，
      // 该调用在原生侧为空操作。
      _mediaController?.requestLocalSyncFrame();
      return Future<void>.value();
    }

    _screenFrameQueuedCount++;
    final packets = _framePacketizer.split(frame);
    final previous = _screenFrameSendChain ?? Future<void>.value();
    late final Future<void> sendFuture;
    sendFuture = previous.then((_) async {
      try {
        for (final packet in packets) {
          socket.add(utf8.encode('${jsonEncode(packet.toHeader())}\n'));
          socket.add(packet.payload);
        }
        await socket.flush();
      } catch (error) {
        BugReportController.instance.log('屏幕帧发送失败：$error');
        _handleDisconnect(error: error);
      } finally {
        _screenFrameQueuedCount--;
        if (identical(_screenFrameSendChain, sendFuture)) {
          _screenFrameSendChain = null;
        }
      }
    });
    _screenFrameSendChain = sendFuture;
    return sendFuture;
  }

  /// 通知对端屏幕采集已开始/停止。停止后主控端应释放解码器并禁用触控。
  bool sendScreenCaptureState({
    required bool active,
    String reason = 'capture_stopped',
    int? width,
    int? height,
  }) {
    final socket = _socket;
    if (socket == null || !_authenticated) return false;
    try {
      final payload = <String, dynamic>{
        'type': 'screen_capture_state',
        'active': active,
        'reason': reason,
      };
      if (width != null && width > 0) payload['width'] = width;
      if (height != null && height > 0) payload['height'] = height;
      socket.add(utf8.encode('${jsonEncode(payload)}\n'));
      return true;
    } catch (error) {
      BugReportController.instance.log('屏幕采集状态发送失败：$error');
      return false;
    }
  }

  /// 请求被控端立即编码一个关键帧，用于丢帧、解码器积压或重连后快速恢复画面。
  bool sendScreenKeyframeRequest() {
    final socket = _socket;
    if (socket == null || !_authenticated) return false;
    try {
      socket.add(utf8.encode(
        '${jsonEncode(<String, dynamic>{'type': 'screen_keyframe_request'})}\n',
      ));
      return true;
    } catch (error) {
      BugReportController.instance.log('屏幕关键帧请求发送失败：$error');
      return false;
    }
  }

  /// 清空尚未解码的画面分片，避免停止采集后旧帧继续出画。
  void clearScreenFrames() {
    _frameReassembler.reset();
    _nativeQueue.resetReassembler();
    _nativeQueue.clearFrameQueue();
    _pendingFrameHeader = null;
    _pendingFramePayload.clear();
  }

  /// 绑定投屏编解码控制器；收到重组完成的远端帧后交给解码器输出到纹理 Surface。
  void attachMediaController(ScreenMediaController? controller) {
    _mediaController = controller;
    controller?.attachSession(this);
  }

  void _onIncomingSocket(Socket socket) async {
    final remoteAddress = _safeRemoteAddress(socket);
    if (remoteAddress == null) {
      unawaited(socket.close());
      return;
    }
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
    final incoming =
        matched ?? LanEndpoint(host: remoteAddress, port: socket.remotePort);
    final trustedHost = trustedIncomingHost;
    final autoAccepted = autoAcceptIncoming &&
        (trustedHost == null || trustedHost == remoteAddress);
    final allowed =
        autoAccepted || (await confirmIncoming?.call(incoming) ?? true);
    if (!allowed) {
      unawaited(socket.close());
      return;
    }
    final connectedPeer = matched ?? incoming;
    if (matched != null) _upsertDiscoveredPeer(matched);
    await _attachHostSocket(socket);
    onPeerConnected?.call(connectedPeer, incoming: true);
    status = '对端已接入 $remoteAddress';
    notifyListeners();
  }

  Future<void> _attachClientSocket(Socket socket, LanEndpoint peer) async {
    _cancelHeartbeat();
    final oldSocket = _socket;
    final oldSubscription = _socketSubscription;
    _socket = null;
    _socketSubscription = null;
    await _closeSocket(oldSocket, oldSubscription);
    configureLanSocket(socket);
    _socket = socket;
    _resetConnectionFlags();
    _lastInboundAt = DateTime.now();
    _peerHeartbeat = false;
    _reconnectPeer = peer;
    _upsertDiscoveredPeer(peer);
    _socketSubscription = socket.listen(
      _onSocketData,
      onError: (error) => _handleDisconnect(error: error),
      onDone: () => _handleDisconnect(reason: 'socket done'),
    );
    _authenticated = true;
    _reconnectAttempts = 0;
    _startHeartbeat();
    onPeerConnected?.call(peer, incoming: false);
  }

  Future<void> _attachHostSocket(Socket socket) async {
    _cancelHeartbeat();
    final oldSocket = _socket;
    final oldSubscription = _socketSubscription;
    _socket = null;
    _socketSubscription = null;
    await _closeSocket(oldSocket, oldSubscription);
    configureLanSocket(socket);
    _socket = socket;
    _resetConnectionFlags();
    _lastInboundAt = DateTime.now();
    _peerHeartbeat = false;
    _authenticated = true;
    _socketSubscription = socket.listen(
      _onSocketData,
      onError: (error) => _handleDisconnect(error: error),
      onDone: () => _handleDisconnect(reason: 'socket done'),
    );
    _startHeartbeat();
  }

  void _onSocketData(List<int> data) {
    _lastInboundAt = DateTime.now();
    _buffer.add(data);
    final appended = _drainBuffer();
    if (appended) notifyListeners();
  }

  void _handleProtocolViolation(String reason) {
    BugReportController.instance.log('分享协议异常，关闭连接：$reason');
    _handleDisconnect(
      error: StateError(reason),
      reason: 'protocol violation: $reason',
    );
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
        if (frameTotal < 0 || frameTotal > _maxFramePayloadBytes) {
          _handleProtocolViolation('非法投屏分片大小：$frameTotal');
          return false;
        }
        final frameRemaining = frameTotal - _pendingFramePayload.length;
        if (frameRemaining <= 0) {
          if (_finishPendingFrame()) appended = true;
          continue;
        }
        final frameTake = math.min(frameRemaining, bytes.length - offset);
        if (_pendingFramePayload.length + frameTake >
            _maxFramePayloadBytes) {
          _handleProtocolViolation('投屏分片超出内存上限');
          return false;
        }
        _pendingFramePayload.add(bytes.sublist(offset, offset + frameTake));
        offset += frameTake;
        progressUpdated = true;
        if (_pendingFramePayload.length >= frameTotal) {
          if (_finishPendingFrame()) appended = true;
        }
        continue;
      }

      if (_pendingHeader != null) {
        final total = (_pendingHeader!['size'] as num? ?? 0).toInt();
        if (total < 0) {
          _handleProtocolViolation('非法文件大小：$total');
          return false;
        }
        final remaining = total - _pendingFileReceived;
        if (remaining <= 0) {
          _startPendingFileWrite();
          continue;
        }
        final take = math.min(remaining, bytes.length - offset);
        try {
          _pendingFileHandle?.writeFromSync(
            bytes,
            offset,
            offset + take,
          );
        } catch (error) {
          BugReportController.instance.log('接收文件写入失败：$error');
          _handleProtocolViolation('接收文件写入失败');
          return false;
        }
        _pendingFileReceived += take;
        offset += take;
        _updatePendingFileProgress();
        progressUpdated = true;
        if (_pendingFileReceived >= total) {
          _startPendingFileWrite();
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
      if (newline == null) {
        if (_buffer.length > _maxControlHeaderBytes) {
          _handleProtocolViolation('控制消息头过长');
          return false;
        }
        break;
      }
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

      if (!_authenticated) continue;

      if (header['type'] == 'screen_keyframe_request') {
        onScreenKeyframeRequested?.call();
        continue;
      }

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
        final size = (header['size'] as num? ?? 0).toInt();
        if (size < 0) {
          _handleProtocolViolation('非法文件大小：$size');
          return false;
        }
        try {
          final directory = _receivedDirectory;
          if (directory == null) {
            throw StateError('接收目录尚未初始化');
          }
          directory.createSync(recursive: true);
          final safeName = (header['fileName'] as String? ?? 'received.bin')
              .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
          final target = File(
            '${directory.path}/${DateTime.now().millisecondsSinceEpoch}_$safeName',
          );
          _pendingFileTarget = target;
          _pendingFileHandle = target.openSync(mode: FileMode.write);
        } catch (error) {
          BugReportController.instance.log('创建接收文件失败：$error');
          _handleProtocolViolation('创建接收文件失败');
          return false;
        }
        _pendingHeader = header;
        _pendingFileReceived = 0;
        final messageId = header['messageId'] as String? ?? _nextId();
        _pendingMessageId = messageId;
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
      } else if (header['type'] == 'screen_capture_state') {
        final active = header['active'] == true;
        final reason = header['reason']?.toString() ?? '';
        final width = (header['width'] as num?)?.toInt();
        final height = (header['height'] as num?)?.toInt();
        captureState.value =
            active ? ScreenCaptureState.active : ScreenCaptureState.stopped;
        onScreenCaptureStateChanged?.call(
          active,
          reason,
          width: width,
          height: height,
        );
      } else if (header['type'] == 'frame') {
        final payloadSize = (header['payloadSize'] as num? ?? 0).toInt();
        if (payloadSize < 0 || payloadSize > _maxFramePayloadBytes) {
          _handleProtocolViolation('非法投屏分片大小：$payloadSize');
          return false;
        }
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
    final received = _pendingFileReceived;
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

  bool _finishFramePacket(Map<String, dynamic>? header, Uint8List payload) {
    if (header == null) return false;
    final packet = ScreenFramePacket(
      sequence: (header['sequence'] as num? ?? 0).toInt(),
      partIndex: (header['partIndex'] as num? ?? 0).toInt(),
      partCount: (header['partCount'] as num? ?? 1).toInt(),
      width: (header['width'] as num? ?? 0).toInt(),
      height: (header['height'] as num? ?? 0).toInt(),
      codec: codecFromWire(header['codec'] as String?),
      payload: payload,
      codecConfig: header['codecConfig'] == true,
    );
    // SPS/PPS 通常只有一个小包，且 Rust 重组 FFI 暂不传递 codecConfig 标志；
    // 直接走 Dart 重组，确保它以解码器配置帧而不是普通视频帧入队。
    final nativeFrame = packet.codecConfig ? null : _nativeQueue.reassemblePacket(packet);
    final frame = nativeFrame ?? _frameReassembler.add(packet);
    if (frame != null) {
      // 重组完成后立即送入原生解码器；不在 Dart/Rust 再保留整帧队列，
      // 避免弱网积压时占用大量内存，解码侧的短时缓冲由原生队列控制。
      unawaited(_mediaController?.decodeFrame(frame));
      return true;
    }
    return false;
  }

  void _startPendingFileWrite() {
    final future = _finishPendingFile().catchError((_) {});
    _activeReceiveWrite = future;
    unawaited(
      future.whenComplete(() {
        if (identical(_activeReceiveWrite, future)) {
          _activeReceiveWrite = null;
        }
      }),
    );
  }

  Future<void> _waitForActiveFileIo() async {
    try {
      await Future.wait<void>([
        if (_activeFileSend != null)
          _activeFileSend!.catchError((_) {}),
        if (_activeReceiveWrite != null)
          _activeReceiveWrite!.catchError((_) {}),
      ]).timeout(const Duration(seconds: 5));
    } catch (_) {
      // 关闭分享时 Socket 已断开，未完成的文件读写不应阻塞缓存清理。
    }
  }

  Future<void> _deleteDirectoryContents(Directory directory) async {
    if (!await directory.exists()) return;
    final entries = await directory.list(recursive: false).toList();
    for (final entity in entries) {
      try {
        if (entity is File) {
          await entity.delete();
        } else if (entity is Directory) {
          await entity.delete(recursive: true);
        }
      } catch (_) {
        // 单个缓存文件删除失败时继续清理其余文件。
      }
    }
    try {
      await directory.delete();
    } catch (_) {
      // 目录仍被占用时保留空目录，下次接收文件会继续复用。
    }
  }

  Future<void> _cleanupShareCacheFiles() async {
    try {
      final documents = await getApplicationDocumentsDirectory();
      await _deleteDirectoryContents(
        Directory('${documents.path}/received_share'),
      );
    } catch (error) {
      BugReportController.instance.log('清理接收文件缓存失败：$error');
    }

    try {
      final temporary = await getTemporaryDirectory();
      await _deleteDirectoryContents(
        Directory('${temporary.path}/file_picker'),
      );
    } catch (error) {
      BugReportController.instance.log('清理上传文件缓存失败：$error');
    }
  }

  void _discardPendingFile() {
    final handle = _pendingFileHandle;
    final target = _pendingFileTarget;
    _pendingFileHandle = null;
    _pendingFileTarget = null;
    _pendingFileReceived = 0;
    if (handle != null) {
      try {
        handle.closeSync();
      } catch (_) {
        // 断开时文件句柄可能已关闭，忽略重复关闭异常。
      }
    }
    if (target != null) {
      try {
        target.deleteSync();
      } catch (_) {
        // 临时接收文件删除失败不阻断断开流程，关闭分享时还会清理目录。
      }
    }
  }

  Future<void> _finishPendingFile() async {
    final header = _pendingHeader;
    final handle = _pendingFileHandle;
    final savedFile = _pendingFileTarget;
    final messageId = _pendingMessageId;
    _pendingHeader = null;
    _pendingFileHandle = null;
    _pendingFileTarget = null;
    _pendingFileReceived = 0;
    _pendingMessageId = null;

    if (header == null || handle == null || savedFile == null) {
      try {
        handle?.closeSync();
      } catch (_) {}
      return;
    }

    try {
      await handle.close();
    } catch (error) {
      BugReportController.instance.log('关闭接收文件失败：$error');
      try {
        savedFile.deleteSync();
      } catch (_) {}
      rethrow;
    }

    final fileSize = await savedFile.length();
    final completed = ShareMessage(
      id: messageId ?? _nextId(),
      mine: false,
      time: DateTime.now(),
      type: 'file',
      fileName: header['fileName'] as String?,
      fileSize: fileSize,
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

  String? _safeRemoteAddress(Socket? socket) {
    if (socket == null) return null;
    try {
      return socket.remoteAddress.address;
    } catch (_) {
      // Socket 已关闭或底层地址不可用时读取 remoteAddress 都可能抛异常；
      // 断线清理和定时任务必须继续执行，不能让异常阻断状态复位。
      return null;
    }
  }

  Future<void> _closeSocket(
    Socket? socket,
    StreamSubscription<List<int>>? subscription,
  ) async {
    if (subscription != null) {
      try {
        await subscription.cancel();
      } catch (_) {
        // 订阅可能已因错误事件关闭，忽略取消异常。
      }
    }
    if (socket == null) return;
    try {
      await socket.close();
    } catch (_) {
      // 错误事件回调中直接 close 可能遇到 StreamSink 仍绑定；强制销毁兜底。
      try {
        socket.destroy();
      } catch (_) {}
    }
  }

  void _handleDisconnect({Object? error, String reason = 'socket closed'}) {
    if (_disconnectHandled) return;
    _disconnectHandled = true;

    final wasAuthenticated = _authenticated;
    final disconnectedHost = _safeRemoteAddress(_socket);
    BugReportController.instance.log(
      '分享通道断开：$disconnectedHost，原因=$reason'
      '${error == null ? '' : '，错误=$error'}，已认证=$wasAuthenticated，'
      '投屏期望=$screenChannelWanted',
    );
    final socket = _socket;
    final subscription = _socketSubscription;
    _cancelHeartbeat();
    _socket = null;
    _socketSubscription = null;
    unawaited(_closeSocket(socket, subscription));
    _clearReceiveBuffer();
    captureState.value = ScreenCaptureState.unknown;
    clearScreenFrames();
    if (disconnectedHost != null) {
      _removePeerByHost(disconnectedHost);
    }
    if (wasAuthenticated && !autoReconnect && screenChannelWanted) {
      onScreenChannelDisconnected?.call();
    }

    final peer = _reconnectPeer;
    if (wasAuthenticated && peer != null && _canAutoReconnect) {
      _reconnectAttempts++;
      final seconds = math.min(10, 1 << (_reconnectAttempts - 1));
      _reconnectTimer = Timer(
        Duration(seconds: seconds),
        () => _reconnect(peer),
      );
      status = '连接已断开，正在重连…';
    } else if (wasAuthenticated &&
        peer != null &&
        autoReconnect &&
        _backgrounded) {
      status = '连接已断开，回到前台后重连';
    } else {
      status = '连接已断开';
    }
    notifyListeners();
  }

  Future<void> _reconnect(LanEndpoint peer) async {
    if (_disposed || !_canAutoReconnect) return;
    try {
      final socket = await connectLanSocket(
        peer.host,
        peer.port,
        timeout: reconnectConnectTimeout,
      );
      await _attachClientSocket(socket, peer);
      _reconnectAttempts = 0;
      _reconnectTimer = null;
      status = '重连成功 ${peer.host}:${peer.port}';
    } catch (error) {
      BugReportController.instance.log('分享会话重连失败：$error');
      if (!_canAutoReconnect) {
        _reconnectTimer = null;
        return;
      }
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

  /// 回前台或网络恢复时立即重连用户主动建立的分享通道。
  /// 投屏临时通道保持 autoReconnect=false，避免后台自动弹窗。
  void reconnectNow() {
    if (_lifecycleState == AppLifecycleState.resumed) {
      _backgrounded = false;
    }
    if (_disposed ||
        !_canAutoReconnect ||
        _socket != null ||
        _reconnectTimer != null) {
      return;
    }
    final peer = _reconnectPeer;
    if (peer == null) return;
    BugReportController.instance.log('分享通道回前台后立即尝试重连');
    unawaited(_reconnect(peer));
  }

  void _startHeartbeat() {
    _cancelHeartbeat();
    _heartbeatTimer = Timer.periodic(heartbeatInterval, (_) async {
      if (_disposed || !_authenticated || _socket == null) return;
      final now = DateTime.now();
      if (_peerHeartbeat && now.difference(_lastInboundAt) > heartbeatTimeout) {
        BugReportController.instance.log('分享通道心跳超时，准备断开重连');
        _handleDisconnect();
        return;
      }
      // 文件或屏幕帧正在分块传输时不插入心跳，避免接收端把心跳字节当成文件载荷。
      if (_sendingFile ||
          _pendingHeader != null ||
          _pendingFrameHeader != null) {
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
    if (socket == null || !_authenticated || _disposed) return;
    try {
      socket.add(utf8.encode('${jsonEncode({'type': 'ping'})}\n'));
    } catch (error) {
      BugReportController.instance.log('分享通道心跳发送失败：$error');
      _handleDisconnect();
    }
  }

  Future<void> _sendHeartbeatPong() async {
    final socket = _socket;
    if (socket == null || !_authenticated || _disposed) return;
    try {
      socket.add(utf8.encode('${jsonEncode({'type': 'pong'})}\n'));
    } catch (_) {
      // 对端已无法接收时，由 Socket 错误事件统一断开。
    }
  }

  void _resetConnectionFlags() {
    _authenticated = false;
    _disconnectHandled = false;
    _screenFrameSendChain = null;
    _screenFrameQueuedCount = 0;
  }

  void _clearReceiveBuffer() {
    _buffer.clear();
    _pendingHeader = null;
    _discardPendingFile();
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
    if (addresses.isEmpty) {
      addresses.add(InternetAddress('255.255.255.255'));
    }
    _cachedBroadcastAddresses = addresses;
    return addresses;
  }

  void _notifyReceivedMessage(ShareMessage message) {
    if (message.mine) return;
    if (_lifecycleState == AppLifecycleState.resumed) return;

    final peer = _safeRemoteAddress(_socket) ?? '局域网设备';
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

  @override
  void dispose() {
    _disposed = true;
    _discoveryWanted = false;
    WidgetsBinding.instance.removeObserver(this);
    _advertiseTimer?.cancel();
    _reconnectTimer?.cancel();
    _discoveryRebindTimer?.cancel();
    _networkMonitor?.stop();
    _cancelHeartbeat();
    _peerExpiryTimer?.cancel();
    _peerExpiryTimer = null;
    _socketSubscription?.cancel();
    _socket?.close();
    _server?.close();
    _datagramSubscription?.cancel();
    _datagram?.close();
    _sender?.close();
    _sender = null;
    _cachedBroadcastAddresses = null;
    peers.clear();
    _peerSeenAt.clear();
    messages.clear();
    unawaited(_multicast.release());
    unawaited(_stopBackgroundService());
    unawaited(
      _waitForActiveFileIo().then((_) => _cleanupShareCacheFiles()),
    );
    super.dispose();
  }
}
