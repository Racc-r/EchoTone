import 'dart:async';
import 'dart:io';

/// 局域网设备端点：配对成功后主控端按 IP:端口连接被控端。
/// 发现阶段可用 UDP 广播；正式帧流与触控事件后续走 TCP Socket，避免 UDP 丢帧。
class LanEndpoint {
  final String host;
  final int port;
  final String? deviceName;
  final String? pairingCode;
  final String? model;
  final String? nickname;
  final String? deviceId;
  final String? androidId;
  final String? imei;
  final bool isLocal;
  Socket? _socket;

  LanEndpoint({
    required this.host,
    required this.port,
    this.deviceName,
    this.pairingCode,
    this.model,
    this.nickname,
    this.deviceId,
    this.androidId,
    this.imei,
    this.isLocal = false,
  });

  bool get isValid => host.isNotEmpty && port > 0 && port < 65536;

  LanEndpoint copyWith({String? host}) {
    return LanEndpoint(
      host: host ?? this.host,
      port: port,
      deviceName: deviceName,
      pairingCode: pairingCode,
      model: model,
      nickname: nickname,
      deviceId: deviceId,
      androidId: androidId,
      imei: imei,
      isLocal: isLocal,
    );
  }

  /// 分享页展示为“昵称-机型”；缺少昵称或机型时回退到可用字段。
  String get displayName {
    final name = nickname?.trim() ?? '';
    final deviceModel = model?.trim() ?? '';
    if (name.isEmpty) return deviceModel.isEmpty ? '未知设备' : deviceModel;
    return deviceModel.isEmpty ? name : '$name-$deviceModel';
  }

  /// 判断两个端点是否指向同一台本机；用于控制/分享会话排除自连。
  bool isSelfEndpoint(LanEndpoint? other) {
    if (other == null) return false;
    if (host.trim() == other.host.trim() &&
        (host == '127.0.0.1' || host == '::1' || host == 'localhost')) {
      return true;
    }
    final localId = deviceId?.trim();
    final peerId = other.deviceId?.trim();
    if (localId != null && localId.isNotEmpty && localId == peerId) return true;
    return host.trim() == other.host.trim();
  }

  Future<void> connect() async {
    if (!isValid) throw StateError('局域网端点地址不合法');
    final oldSocket = _socket;
    _socket = await Socket.connect(host, port).timeout(
      const Duration(seconds: 8),
      onTimeout: () => throw const SocketException(
        '连接被控端超时，请确认两台设备处于同一 Wi-Fi，且被控端监听已启动',
      ),
    );
    await oldSocket?.close();
  }

  Socket? get socket => _socket;

  Future<void> close() async {
    await _socket?.close();
    _socket = null;
  }

  Map<String, dynamic> toMap() => {
        'host': host,
        'port': port,
        'deviceName': deviceName,
        'pairingCode': pairingCode,
        'model': model,
        'nickname': nickname,
        'deviceId': deviceId,
        'androidId': androidId,
        'imei': imei,
        'isLocal': isLocal,
      };

  factory LanEndpoint.fromMap(Map<String, dynamic> map) => LanEndpoint(
        host: map['host'] as String? ?? '',
        port: (map['port'] as num? ?? 0).toInt(),
        deviceName: map['deviceName'] as String?,
        pairingCode: map['pairingCode'] as String?,
        model: map['model'] as String?,
        nickname: map['nickname'] as String?,
        deviceId: map['deviceId'] as String?,
        androidId: map['androidId'] as String?,
        imei: map['imei'] as String?,
        // 收到的广播一定是对端端点；发送端自身的 isLocal 标记不能带到本机解析结果里。
        isLocal: false,
      );
}
