import 'dart:io';

import 'package:flutter/foundation.dart';

import 'app_preferences.dart';
import 'device_info.dart';

/// Android 15 对应的 API 级别；旧版降级判断保留给需要显式检查的调用方。
const int android15SdkInt = 35;

bool useLegacyMaterialUi(int sdkInt) => sdkInt < android15SdkInt;

/// 运行时平台兼容开关。
///
/// 自 0.2.1.0 起不再因为 Android 版本低于 15 自动关闭悬浮底栏；低版本降级只由
/// 设置内的“低Android版本兼容模式”触发，Android 9 及以下强制启用。
class PlatformCompatibility {
  PlatformCompatibility._();

  static final PlatformCompatibility instance = PlatformCompatibility._();

  bool _resolved = false;
  bool _legacyUi = false;
  int? _sdkInt;

  /// 是否启用低 Android 兼容模式（标准 Material 导航、纯色面板、关闭新动画）。
  bool get legacyUi {
    if (!Platform.isAndroid) return false;
    return _resolved ? _legacyUi : false;
  }

  int? get sdkInt => _sdkInt;

  bool get android9OrBelow {
    final sdk = _sdkInt;
    return sdk != null && sdk > 0 && sdk <= 28;
  }

  bool get compatibilityForced => android9OrBelow;

  Future<void> ensureInitialized() async {
    if (!Platform.isAndroid) {
      _resolved = true;
      return;
    }

    try {
      final info = await DeviceInfoController.instance.getPlatformInfo();
      _sdkInt = info.sdkInt;
    } catch (_) {
      _sdkInt = null;
    }
    final forced = android9OrBelow;
    _legacyUi = forced || AppPreferences.instance.lowAndroidCompatibilityMode;
    _resolved = true;
  }

  @visibleForTesting
  void debugSetState({required bool resolved, required bool legacyUi, int? sdkInt}) {
    _resolved = resolved;
    _legacyUi = legacyUi;
    _sdkInt = sdkInt;
  }
}
