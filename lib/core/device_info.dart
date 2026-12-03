import 'package:flutter/services.dart';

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
    'com.example.remotecontrol/device_info',
  );

  Future<DeviceIdentity> getIdentity() async {
    final map = await _channel.invokeMethod<Map<dynamic, dynamic>>(
          'getIdentity',
        ) ??
        const <dynamic, dynamic>{};
    return DeviceIdentity.fromMap(map);
  }
}
