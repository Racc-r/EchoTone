import 'dart:async';
import 'dart:io';

import '../core/bug_report.dart';
import 'lan_addresses.dart';
import 'lan_socket_helpers.dart';

/// 局域网设备端点：配对成功后主控端按 IP:端口连接被控端。
class LanEndpoint {
  static const String windowsModel = 'Windows PC';
  static const String windowsDisplayLabel = 'Windows设备';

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
    this.isManual = false,
    this.hosts = const <String>[],
  });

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
  /// 是否由用户手动输入 IP[:端口] 创建；只用于本机状态展示，不随协议发送。
  final bool isManual;
  final List<String> hosts;
  Socket? _socket;
  String? connectedHost;

  bool get isValid => host.isNotEmpty && port > 0 && port < 65536;

  /// Windows 端当前通过 discovery 的 model 字段传递平台；手动地址没有
  /// discovery 信息，调用方可用 [windowsModel] 标记为 Windows 设备。
  bool get isWindows {
    final raw = model?.trim().toLowerCase() ?? '';
    return raw == 'windows pc' ||
        raw == 'windows设备' ||
        raw.contains('windows');
  }

  String get deviceTypeLabel {
    if (isWindows) return windowsDisplayLabel;
    return model?.trim() ?? '';
  }

  /// 发现报文中配对码需要是非空字符串；空串按“没有验证码”处理。
  bool get hasPairingCode => (pairingCode?.trim() ?? '').isNotEmpty;

  bool get isConnectable {
    if (!isValid) return false;
    final parsed = InternetAddress.tryParse(host.trim());
    return parsed != null &&
        parsed.type == InternetAddressType.IPv4 &&
        host.trim() != '0.0.0.0';
  }

  List<String> get connectionHosts {
    final result = <String>[];
    for (final candidate in <String>[host, ...hosts]) {
      final value = candidate.trim();
      if (!LanAddressUtils.isValidIPv4(value) || value == '0.0.0.0') continue;
      if (!result.contains(value)) result.add(value);
    }
    return result;
  }

  LanEndpoint copyWith({String? host, List<String>? hosts, bool? isManual}) {
    final updatedHost = host ?? this.host;
    final effectiveHosts = hosts ?? this.hosts;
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
      isManual: isManual ?? this.isManual,
      hosts: <String>[
        updatedHost,
        ...effectiveHosts.where((address) => address != updatedHost),
      ],
    );
  }

  String get displayName {
    final name = nickname?.trim() ?? '';
    final deviceType = deviceTypeLabel;
    if (name.isEmpty) return deviceType.isEmpty ? '未知设备' : deviceType;
    if (deviceType.isEmpty) return name;
    if (name == deviceType) return name;
    return '$name-$deviceType';
  }

  /// 解析手动输入的 IPv4[:port]；不合法、IPv6、域名和 0.0.0.0 都返回 null。
  static LanEndpoint? parseManualAddress(
    String input, {
    required int defaultPort,
    String? model,
    bool isManual = false,
  }) {
    final text = input.trim();
    if (text.isEmpty) return null;
    final parts = text.split(':');
    if (parts.length > 2) return null;
    final host = parts.first.trim();
    final parsed = InternetAddress.tryParse(host);
    if (parsed == null ||
        parsed.type != InternetAddressType.IPv4 ||
        host == '0.0.0.0') {
      return null;
    }
    final port = parts.length == 2
        ? int.tryParse(parts[1].trim())
        : defaultPort;
    if (port == null || port <= 0 || port > 65535) return null;
    return LanEndpoint(
      host: host,
      port: port,
      model: model,
      isManual: isManual,
    );
  }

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
        final socket = await connectLanSocket(candidate, port, timeout: timeout);
        final oldSocket = _socket;
        _socket = socket;
        host = candidate;
        connectedHost = candidate;
        await oldSocket?.close();
        BugReportController.instance.log('局域网控制端口连接成功：$candidate:$port');
        return;
      } catch (error) {
        lastError = error;
        BugReportController.instance.log(
          '局域网控制端口候选地址连接失败：$candidate:$port，错误：$error',
        );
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
      isLocal: false,
    );
  }
}
