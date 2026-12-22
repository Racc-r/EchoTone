import 'dart:convert';
import 'dart:io';

/// 局域网连接请求的统一仲裁结果。
class ConnectionOfferDecision {
  final bool accept;
  final String reason;

  const ConnectionOfferDecision._(this.accept, this.reason);

  factory ConnectionOfferDecision.accept() =>
      const ConnectionOfferDecision._(true, ConnectionOfferReasons.accepted);

  factory ConnectionOfferDecision.reject(String reason) =>
      ConnectionOfferDecision._(false, reason);
}

class ConnectionOfferReasons {
  static const String accepted = 'accepted';
  static const String duplicate = 'duplicate';
  static const String busy = 'busy';
  static const String alreadyConnected = 'already_connected';
  static const String tieLost = 'tie_lost';
  static const String userDenied = 'user_denied';
  static const String rejected = 'rejected';

  const ConnectionOfferReasons._();
}

/// 处理两台设备同时互连时的请求风暴。
///
/// 同一对端的确认弹窗未结束前，重复 TCP 连接直接拒绝；已有接入连接时，
/// 其他设备的请求也不再弹窗。双方都开启监听并主动连接时，用稳定的设备
/// 标识（缺失时退回 IP）比较结果决定哪一侧入站请求获胜，避免两边同时
/// 弹窗、互相顶掉 Socket 后自动重连。
class IncomingConnectionGate {
  final String? localDeviceId;
  final String? localHost;
  final Duration pendingTimeout;

  final Map<String, DateTime> _pendingSince = {};
  String? _activeKey;
  String? _activeHost;
  String? _outgoingAttemptKey;

  IncomingConnectionGate({
    this.localDeviceId,
    this.localHost,
    this.pendingTimeout = const Duration(seconds: 30),
  });

  /// 标记本机正在主动连接同一对端。只有双方同时发起连接时才需要 IP/ID
  /// 胜负仲裁；普通主控端连入不应因为本机 IP 排序靠后而在弹窗前被拒绝。
  void markOutgoingAttempt(String remoteHost, String? remoteDeviceId) {
    _outgoingAttemptKey = _key(remoteHost, remoteDeviceId);
  }

  void clearOutgoingAttempt() {
    _outgoingAttemptKey = null;
  }

  String _key(String remoteHost, String? remoteDeviceId) {
    final id = remoteDeviceId?.trim() ?? '';
    if (id.isNotEmpty) return 'id:$id';
    return 'ip:${remoteHost.trim()}';
  }

  void _expirePending(DateTime now) {
    _pendingSince.removeWhere(
      (_, since) => now.difference(since) > pendingTimeout,
    );
  }

  ConnectionOfferDecision evaluate({
    required String remoteHost,
    String? remoteDeviceId,
    DateTime? now,
  }) {
    final current = now ?? DateTime.now();
    _expirePending(current);

    final key = _key(remoteHost, remoteDeviceId);
    if (_activeKey != null) {
      if (_activeKey == key) {
        return ConnectionOfferDecision.reject(
          ConnectionOfferReasons.alreadyConnected,
        );
      }
      return ConnectionOfferDecision.reject(ConnectionOfferReasons.busy);
    }

    if (_pendingSince.containsKey(key)) {
      return ConnectionOfferDecision.reject(ConnectionOfferReasons.duplicate);
    }

    final simultaneousOutgoing = _outgoingAttemptKey == key;
    if (simultaneousOutgoing &&
        !_localWins(remoteHost, remoteDeviceId)) {
      return ConnectionOfferDecision.reject(ConnectionOfferReasons.tieLost);
    }

    _pendingSince[key] = current;
    return ConnectionOfferDecision.accept();
  }

  void markAccepted(String remoteHost, String? remoteDeviceId) {
    final key = _key(remoteHost, remoteDeviceId);
    _pendingSince.remove(key);
    if (_outgoingAttemptKey == key) _outgoingAttemptKey = null;
    _activeKey = key;
    _activeHost = remoteHost;
  }

  void markDeclined(String remoteHost, String? remoteDeviceId) {
    final key = _key(remoteHost, remoteDeviceId);
    _pendingSince.remove(key);
    if (_outgoingAttemptKey == key) _outgoingAttemptKey = null;
  }

  void markClosed({String? remoteHost, String? remoteDeviceId}) {
    final host = remoteHost?.trim();
    final id = remoteDeviceId?.trim();
    final key = _key(host ?? '', id);
    if (_outgoingAttemptKey == key) _outgoingAttemptKey = null;
    if (id != null && id.isNotEmpty) {
      if (_activeKey == 'id:$id') _clearActive();
      return;
    }
    if (host != null && host.isNotEmpty && _activeHost == host) {
      _clearActive();
    }
  }

  void clearActive() => _clearActive();

  void reset() {
    _pendingSince.clear();
    _outgoingAttemptKey = null;
    _clearActive();
  }

  void _clearActive() {
    _activeKey = null;
    _activeHost = null;
  }

  bool _localWins(String remoteHost, String? remoteDeviceId) {
    // 本机回环连接保留旧测试/本地调试路径，不参与两台真机的 IP 胜负仲裁。
    final peerHost = remoteHost.trim().toLowerCase();
    if (peerHost == '127.0.0.1' ||
        peerHost == '::1' ||
        peerHost == 'localhost') {
      return true;
    }

    final localId = localDeviceId?.trim() ?? '';
    final peerId = remoteDeviceId?.trim() ?? '';
    if (localId.isNotEmpty && peerId.isNotEmpty) {
      if (localId == peerId) return false;
      return localId.compareTo(peerId) < 0;
    }

    final localIp = localHost?.trim() ?? '';
    final peerIp = remoteHost.trim();
    if (localIp.isNotEmpty && peerIp.isNotEmpty) {
      return localIp.compareTo(peerIp) < 0;
    }

    // 身份和地址都缺失时保留旧行为：交给用户确认，避免误杀正常连接。
    return true;
  }
}

/// 服务端在关闭 TCP 前告诉客户端“这是明确拒绝，不要自动重连”。
class ConnectionRejection {
  static const String type = 'connection_rejected';

  const ConnectionRejection._();

  static String encode(String reason) =>
      '${jsonEncode({'type': type, 'reason': reason})}\n';

  static String? reasonFromHeader(Map<String, dynamic> header) {
    final reason = header['reason'];
    if (reason is String && reason.trim().isNotEmpty) return reason.trim();
    return null;
  }

  static Future<void> rejectSocket(Socket socket, String reason) async {
    try {
      socket.add(utf8.encode(encode(reason)));
      await socket.flush().timeout(const Duration(milliseconds: 300));
    } catch (_) {
      // 对端可能已经关闭，尽力发送即可。
    }
    await socket.close();
  }
}
