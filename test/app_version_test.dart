import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/core/app_version.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('com.qikexing.echotone/app_info');

  setUp(() {
    AppVersion.debugReset();
  });

  test('未读取原生信息时使用兜底版本', () {
    expect(AppVersion.versionName, AppVersion.fallbackVersionName);
    expect(AppVersion.versionCode, AppVersion.fallbackVersionCode);
  });

  test('启动后从原生 PackageManager 信息读取版本', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      expect(call.method, 'getAppInfo');
      return <String, dynamic>{
        'packageName': 'com.qikexing.echotone.debug',
        'versionName': 'BETA-0.1.0.0-72.0.1',
        'versionCode': 72,
      };
    });

    await AppVersion.ensureInitialized();

    expect(AppVersion.versionName, 'BETA-0.1.0.0-72.0.1');
    expect(AppVersion.versionCode, 72);
  });

  test('原生通道失败时保留兜底版本且不抛异常', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (MethodCall call) async {
      throw PlatformException(code: 'FAILED', message: 'unavailable');
    });

    await AppVersion.ensureInitialized();

    expect(AppVersion.versionName, AppVersion.fallbackVersionName);
    expect(AppVersion.versionCode, AppVersion.fallbackVersionCode);
  });
}
