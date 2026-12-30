import 'dart:convert';
import 'dart:io';

/// 局域网连接请求的统一仲裁结果。
class ConnectionOfferDecision {
  const ConnectionOfferDecision._(this.accept, this.reason);

  factory ConnectionOfferDecision.accept() =>
      const ConnectionOfferDecision._(true, ConnectionOfferReasons.accepted);

  factory ConnectionOfferDecision.reject(String reason) =>
      ConnectionOfferDecision._(false, reason);

  final bool accept;
  final String reason;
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
class IncomingConnectionGate {
  IncomingConnectionGate({
    this.localDeviceId,
    this.localHost,
    this.pendingTimeout = const Duration(seconds: 30),
  });

  final String? localDeviceId;
  final String? localHost;
  final Duration pendingTimeout;

  final Map<String, DateTime> _pendingSince = {};
  String? _activeKey;
  String? _activeHost;
  String? _outgoingAttemptKey;

  void markOutgoingAttempt(String remoteHost, String? remoteDeviceId) {
    _outgoingAttemptKey = _key(remoteHost, remoteDeviceId);
  }

  void clearOutgoingAttempt() {
    _outgoingAttemptKey = null;
  }

  String _key(String remoteHost, String? remoteDeviceId) {
    final id = remoteDeviceId?.trim() ?? '';
    return id.isNotEmpty ? 'id:$id' : 'ip:${remoteHost.trim()}';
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
      return ConnectionOfferDecision.reject(
        _activeKey == key
            ? ConnectionOfferReasons.alreadyConnected
            : ConnectionOfferReasons.busy,
      );
    }
    if (_pendingSince.containsKey(key)) {
      return ConnectionOfferDecision.reject(ConnectionOfferReasons.duplicate);
    }
    if (_outgoingAttemptKey == key && !_localWins(remoteHost, remoteDeviceId)) {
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
    final peerHost = remoteHost.trim().toLowerCase();
    if (peerHost == '127.0.0.1' || peerHost == '::1' || peerHost == 'localhost') {
      return true;
    }
    final localId = localDeviceId?.trim() ?? '';
    final peerId = remoteDeviceId?.trim() ?? '';
    if (localId.isNotEmpty && peerId.isNotEmpty) {
      return localId != peerId && localId.compareTo(peerId) < 0;
    }
    final localIp = localHost?.trim() ?? '';
    final peerIp = remoteHost.trim();
    if (localIp.isNotEmpty && peerIp.isNotEmpty) {
      return localIp.compareTo(peerIp) < 0;
    }
    return true;
  }
}

/// 服务端在关闭 TCP 前告诉客户端这是明确拒绝，不要自动重连。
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
