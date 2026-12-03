import 'dart:async';

import 'lan_endpoint.dart';

/// BLE 配对广播占位。
///
/// 目标链路：
/// 1. 被控端把 6 位验证码通过 BLE Advertisement 广播出去；
/// 2. 主控端扫描到广播包，读取验证码并和本机输入/自动填充结果比对；
/// 3. 匹配成功后，主控端再通过局域网 TCP Socket 连接被控端。
///
/// 当前 Flutter/Dart 层只定义广播负载与配对状态；真实 BLE 广播/扫描由 Android
/// 原生层（BluetoothLeAdvertiser / BluetoothLeScanner）后续接入。
class BlePairing {
  static const String servicePrefix = 'RC-PAIR:';

  final StreamController<PairingAdvertisement> _advertised =
      StreamController<PairingAdvertisement>.broadcast();

  Stream<PairingAdvertisement> get advertised => _advertised.stream;

  /// 被控端：组装待广播的验证码负载。
  static String buildPayload(String code) => '$servicePrefix$code';

  static String? extractCode(String payload) {
    if (!payload.startsWith(servicePrefix)) return null;
    final code = payload.substring(servicePrefix.length);
    return RegExp(r'^\d{6}$').hasMatch(code) ? code : null;
  }

  void emitHostAdvertisement({required String code, LanEndpoint? endpoint}) {
    _advertised.add(PairingAdvertisement(code: code, endpoint: endpoint));
  }

  Future<void> dispose() => _advertised.close();
}

class PairingAdvertisement {
  final String code;
  final LanEndpoint? endpoint;

  PairingAdvertisement({required this.code, this.endpoint});
}
