import 'package:flutter/services.dart';

/// 本机机型与稳定设备标识。
///
/// Android 10 起普通应用通常无法读取 IMEI；这里优先读取系统允许的机型与 Android ID，
/// IMEI 不可用时只保留空值，复合设备 ID 由可获取的标识组合生成。
class PlatformSdkInfo {
  final int sdkInt;
  final String release;

  const PlatformSdkInfo({required this.sdkInt, required this.release});

  factory PlatformSdkInfo.fromMap(Map<dynamic, dynamic> map) {
    return PlatformSdkInfo(
      sdkInt: (map['sdkInt'] as num?)?.toInt() ?? 0,
      release: (map['release'] as String? ?? '').trim(),
    );
  }
}

class DeviceIdentity {
  final String model;
  final String androidId;
  final String imei;
  final String deviceId;

  const DeviceIdentity({
    required this.model,
    required this.androidId,
    required this.imei,
    required this.deviceId,
  });

  factory DeviceIdentity.fromMap(Map<dynamic, dynamic> map) {
    final model = (map['model'] as String? ?? '').trim();
    final androidId = (map['androidId'] as String? ?? '').trim();
    final imei = (map['imei'] as String? ?? '').trim();
    final composite = [imei, androidId].where((v) => v.isNotEmpty).join(':');
    return DeviceIdentity(
      model: model.isEmpty ? '未知机型' : model,
      androidId: androidId,
      imei: imei,
      deviceId: composite.isEmpty ? androidId : composite,
    );
  }
}

class DeviceInfoController {
  DeviceInfoController._();

  static final DeviceInfoController instance = DeviceInfoController._();
  static const MethodChannel _channel = MethodChannel(
    'com.qikexing.echotone/device_info',
  );

  Future<DeviceIdentity> getIdentity() async {
    final map = await _channel.invokeMethod<Map<dynamic, dynamic>>(
          'getIdentity',
        ) ??
        const <dynamic, dynamic>{};
    return DeviceIdentity.fromMap(map);
  }

  Future<PlatformSdkInfo> getPlatformInfo() async {
    final map = await _channel.invokeMethod<Map<dynamic, dynamic>>(
          'getPlatformInfo',
        ) ??
        const <dynamic, dynamic>{};
    return PlatformSdkInfo.fromMap(map);
  }

}
