import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 当前安装包版本信息。
///
/// Android 端在启动时通过原生 PackageManager 读取真实的 versionName /
/// versionCode，避免 Gradle 已更新但界面仍显示硬编码旧版本。构建时仍可通过
/// `--dart-define=APP_VERSION_NAME=...` 和 `APP_VERSION_CODE=...` 注入覆盖值。
class AppVersion {
  AppVersion._();

  static const MethodChannel _channel =
      MethodChannel('com.qikexing.echotone/app_info');

  static const String _injectedVersionName = String.fromEnvironment(
    'APP_VERSION_NAME',
    defaultValue: '',
  );

  static const int _injectedVersionCode = int.fromEnvironment(
    'APP_VERSION_CODE',
    defaultValue: 0,
  );

  /// 原生通道不可用时的最后兜底；正常 Android 包会使用 PackageManager 的值。
  static const String fallbackVersionName = 'BETA-0.1.0.6-261230.0.1';
  static const int fallbackVersionCode = 106;

  static String? _runtimeVersionName;
  static int? _runtimeVersionCode;
  static bool _initialized = false;

  @visibleForTesting
  static void debugReset() {
    _runtimeVersionName = null;
    _runtimeVersionCode = null;
    _initialized = false;
  }

  static Future<void> ensureInitialized() async {
    if (_initialized) return;

    try {
      final info =
          await _channel.invokeMapMethod<String, dynamic>('getAppInfo');
      final versionName = info?['versionName'] as String?;
      final versionCode = (info?['versionCode'] as num?)?.toInt();

      if (versionName != null && versionName.trim().isNotEmpty) {
        _runtimeVersionName = versionName.trim();
      }
      if (versionCode != null && versionCode > 0) {
        _runtimeVersionCode = versionCode;
      }
    } catch (_) {
      // 测试环境、非 Android 平台或原生通道暂不可用时使用兜底值。
    } finally {
      _initialized = true;
    }
  }

  static String get versionName {
    if (_injectedVersionName.isNotEmpty) return _injectedVersionName;
    return _runtimeVersionName ?? fallbackVersionName;
  }

  static int get versionCode {
    if (_injectedVersionCode > 0) return _injectedVersionCode;
    return _runtimeVersionCode ?? fallbackVersionCode;
  }
}
