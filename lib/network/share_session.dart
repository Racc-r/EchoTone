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
import 'lan_endpoint.dart';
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
  RawDatagramSocket? _datagram;
  RawDatagramSocket? _sender;
  Timer? _advertiseTimer;
  StreamSubscription<List<int>>? _socketSubscription;

  static const int _maxMessages = 300;

  final List<LanEndpoint> peers = [];
  final List<ShareMessage> messages = [];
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

  ShareSession() {
    WidgetsBinding.instance.addObserver(this);
    unawaited(startDiscovery());
  }

  final BytesBuilder _buffer = BytesBuilder();
  Map<String, dynamic>? _pendingHeader;
  final BytesBuilder _pendingFile = BytesBuilder();
  Directory? _receivedDirectory;

  bool get isConnected => _socket != null;
  bool get isHosting => _server != null;
  bool get isActive => isHosting || isConnected;

  Future<void> startHost({String? pairingCode}) async {
    await startDiscovery();
    _server?.close();
    _server = await ServerSocket.bind(InternetAddress.anyIPv4, servicePort);
    final localIp = await _localIPv4();
    final identity = await DeviceInfoController.instance.getIdentity();
    _localIdentity = identity;
    _currentPairingCode = pairingCode?.trim();
    final endpoint = LanEndpoint(
      host: localIp ?? '0.0.0.0',
      port: _server!.port,
      pairingCode: pairingCode?.trim(),
      model: identity.model,
      deviceId: identity.deviceId,
      androidId: identity.androidId,
      imei: identity.imei,
      isLocal: true,
    );
    localEndpoint = endpoint;
    peers.removeWhere(isSelfEndpoint);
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
    final socket = await Socket.connect(peer.host, peer.port);
    _attachSocket(socket);
    unawaited(_startBackgroundService());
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

  Future<void> stopHost() async {
    _advertiseTimer?.cancel();
    _advertiseTimer = null;
    _socketSubscription?.cancel();
    _socketSubscription = null;
    await _socket?.close();
    _socket = null;
    await _server?.close();
    _server = null;
    _datagram?.close();
    _datagram = null;
    _sender?.close();
    _sender = null;
    unawaited(_multicast.release());
    peers.clear();
    _nativeQueue.clearPeers();
    localEndpoint = null;
    _currentPairingCode = null;
    _cachedBroadcastAddresses = null;
    messages.clear();
    _clearReceiveBuffer();
    await _stopBackgroundService();
    status = '尚未开启分享';
    notifyListeners();
  }

  Future<void> sendText(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty || !isConnected) return;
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

  Future<void> sendFile(File file) async {
    if (!isConnected) return;
    final bytes = await file.readAsBytes();
    final name = file.uri.pathSegments.last;
    final message = ShareMessage(
      id: _nextId(),
      mine: true,
      time: DateTime.now(),
      type: 'file',
      fileName: name,
      fileSize: bytes.length,
      localPath: file.path,
    );
    _appendMessage(message);
    notifyListeners();

    final header = utf8.encode(
      '${jsonEncode({'type': 'file', 'fileName': name, 'size': bytes.length})}\n',
    );
    _socket?.add(header);
    _socket?.add(bytes);
    await _socket?.flush();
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
    _attachSocket(socket);
    status = '对端已接入 $remoteAddress';
    notifyListeners();
  }

  void _attachSocket(Socket socket) {
    _socketSubscription?.cancel();
    _socket?.close();
    _socket = socket;
    _clearReceiveBuffer();
    _socketSubscription = socket.listen(
      _onSocketData,
      onError: (_) => _handleDisconnect(),
      onDone: _handleDisconnect,
    );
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

    while (offset < bytes.length) {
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
      }
    }

    if (offset > 0) {
      final leftover = bytes.sublist(offset);
      _buffer.clear();
      _buffer.add(leftover);
    }
    return appended;
  }

  void _appendMessage(ShareMessage message) {
    messages.add(message);
    if (messages.length > _maxMessages) {
      messages.removeRange(0, messages.length - _maxMessages);
    }
  }

  Future<void> _finishPendingFile() async {
    final header = _pendingHeader;
    final fileBytes = _pendingFile.toBytes();
    _pendingHeader = null;
    _pendingFile.clear();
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

    final message = ShareMessage(
      id: _nextId(),
      mine: false,
      time: DateTime.now(),
      type: 'file',
      fileName: header['fileName'] as String?,
      fileSize: fileBytes.length,
      localPath: savedFile.path,
    );
    _appendMessage(message);
    _notifyReceivedMessage(message);
    notifyListeners();
  }

  void _handleDisconnect() {
    _socketSubscription?.cancel();
    _socket?.close();
    _socket = null;
    _clearReceiveBuffer();
    status = '连接已断开';
    notifyListeners();
  }

  void _clearReceiveBuffer() {
    _buffer.clear();
    _pendingHeader = null;
    _pendingFile.clear();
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

  void _notifyReceivedMessage(ShareMessage message) {
    if (message.mine) return;
    if (_lifecycleState == AppLifecycleState.resumed) return;

    final peer = _socket?.remoteAddress.address ?? '局域网设备';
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
    WidgetsBinding.instance.removeObserver(this);
    _advertiseTimer?.cancel();
    _socketSubscription?.cancel();
    _socket?.close();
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
