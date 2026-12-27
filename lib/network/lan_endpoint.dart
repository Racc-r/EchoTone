import 'dart:async';
import 'dart:io';

import '../core/bug_report.dart';
import 'lan_addresses.dart';
import 'lan_socket_helpers.dart';

/// 局域网设备端点：配对成功后主控端按 IP:端口连接被控端。
/// 发现阶段可用 UDP 广播；正式帧流与触控事件后续走 TCP Socket，避免 UDP 丢帧。
class LanEndpoint {
  String host;
  final int port;
  final String? deviceName;
  final String? pairingCode;
  final String? model;
  final String? nickname;
  final String? deviceId;
  final String? androidId;
  final String? imei;
  final bool isLocal;
  final List<String> hosts;
  Socket? _socket;
  String? connectedHost;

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
    this.hosts = const <String>[],
  });

  bool get isValid => host.isNotEmpty && port > 0 && port < 65536;

  bool get isConnectable {
    if (!isValid) return false;
    final parsed = InternetAddress.tryParse(host.trim());
    return parsed != null &&
        parsed.type == InternetAddressType.IPv4 &&
        host.trim() != '0.0.0.0';
  }

  /// 被控端可能同时有 Wi-Fi、VPN、移动数据和热点地址。广播只带一个首选地址
  /// 时，主控端可能拿到不可路由的网卡地址；这里保留全部候选，TCP 建连时依次尝试。
  List<String> get connectionHosts {
    final result = <String>[];
    for (final candidate in <String>[host, ...hosts]) {
      final value = candidate.trim();
      if (!LanAddressUtils.isValidIPv4(value) || value == '0.0.0.0') continue;
      if (!result.contains(value)) result.add(value);
    }
    return result;
  }

  LanEndpoint copyWith({String? host, List<String>? hosts}) {
    final updatedHost = host ?? this.host;
    final effectiveHosts = hosts ?? this.hosts;
    final mergedHosts = <String>[
      updatedHost,
      ...effectiveHosts.where((address) => address != updatedHost),
    ];
    return LanEndpoint(
      host: updatedHost,
      port: port,
      deviceName: deviceName,
      pairingCode: pairingCode,
      model: model,
      nickname: nickname,
      deviceId: deviceId,
      androidId: androidId,
      imei: imei,
      isLocal: isLocal,
      hosts: mergedHosts,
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
    final localHosts = <String>{host, ...hosts}
        .where((address) => address.trim().isNotEmpty)
        .toSet();
    final peerHosts = <String>{other.host, ...other.hosts}
        .where((address) => address.trim().isNotEmpty)
        .toSet();
    if (peerHosts.any(localHosts.contains)) return true;
    if (host.trim() == other.host.trim() &&
        (host == '127.0.0.1' || host == '::1' || host == 'localhost')) {
      return true;
    }
    final localId = deviceId?.trim();
    final peerId = other.deviceId?.trim();
    if (localId != null && localId.isNotEmpty && localId == peerId) return true;
    return host.trim() == other.host.trim();
  }

  Future<void> connect({
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final candidates = connectionHosts;
    if (candidates.isEmpty) {
      throw StateError('局域网端点没有可连接的 IPv4 地址');
    }

    Object? lastError;
    for (var index = 0; index < candidates.length; index++) {
      final candidate = candidates[index];
      try {
        BugReportController.instance.log(
          '尝试连接局域网控制端口：$candidate:$port'
          '（候选 ${index + 1}/${candidates.length}）',
        );
        final socket =
            await connectLanSocket(candidate, port, timeout: timeout);
        final oldSocket = _socket;
        _socket = socket;
        host = candidate;
        connectedHost = candidate;
        await oldSocket?.close();
        BugReportController.instance.log(
          '局域网控制端口连接成功：$candidate:$port',
        );
        return;
      } catch (error) {
        lastError = error;
        BugReportController.instance.log(
          '局域网控制端口候选地址连接失败：$candidate:$port，错误：$error',
        );
        // 端口拒绝通常意味着目标主机可达但服务未就绪，继续尝试其他网卡
        // 地址意义不大；超时/不可达则继续尝试剩余候选。
        if (_isConnectionRefused(error)) break;
      }
    }

    if (lastError is TimeoutException) {
      throw const SocketException(
        '连接被控端超时，请确认两台设备处于同一可互通 Wi-Fi，'
        '关闭 VPN/私人 DNS，并确认被控端控制服务已启动',
      );
    }
    if (lastError != null) throw lastError;
    throw StateError('局域网端点连接失败');
  }

  bool _isConnectionRefused(Object error) {
    final text = error.toString().toLowerCase();
    return text.contains('connection refused') ||
        text.contains('连接被拒绝') ||
        text.contains('errno=111');
  }

  Socket? get socket => _socket;

  Future<void> close() async {
    await _socket?.close();
    _socket = null;
    connectedHost = null;
  }

  Map<String, dynamic> toMap() => {
        'host': host,
        'hosts': hosts,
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

  factory LanEndpoint.fromMap(Map<String, dynamic> map) {
    final host = map['host'] as String? ?? '';
    final rawHosts = (map['hosts'] as List?)
            ?.whereType<String>()
            .where(LanAddressUtils.isValidIPv4)
            .toList() ??
        <String>[];
    if (LanAddressUtils.isValidIPv4(host) && !rawHosts.contains(host)) {
      rawHosts.insert(0, host);
    }
    return LanEndpoint(
      host: host,
      hosts: rawHosts,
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
}
