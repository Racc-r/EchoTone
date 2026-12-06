import 'dart:io';

import 'device_info.dart';

/// Android 15 对应的 API 级别。低于该级别时启用标准 Material 降级界面，
/// 避开旧版 MIUIX / 玻璃规范组件在部分 Android 13 机型上的显示异常。
const int android15SdkInt = 35;

/// API 级别低于 Android 15 时使用标准 Material 降级界面。
bool useLegacyMaterialUi(int sdkInt) => sdkInt < android15SdkInt;

/// 运行时平台兼容开关。
///
/// 初始化前若运行在 Android 上，先按降级界面处理，避免低版本机型首屏短暂使用
/// 不兼容的玻璃或悬浮导航；非 Android 平台始终使用当前界面。
class PlatformCompatibility {
  PlatformCompatibility._();

  static final PlatformCompatibility instance = PlatformCompatibility._();

  bool _resolved = false;
  bool _legacyUi = false;

  /// 是否启用标准 Material 降级导航与纯色面板。
  bool get legacyUi {
    if (!Platform.isAndroid) return false;
    return !_resolved || _legacyUi;
  }

  Future<void> ensureInitialized() async {
    if (!Platform.isAndroid) {
      _resolved = true;
      return;
    }

    try {
      final info = await DeviceInfoController.instance.getPlatformInfo();
      _legacyUi = useLegacyMaterialUi(info.sdkInt);
    } catch (_) {
      // 通道不可用时保守降级，优先保证旧机型界面可正常显示。
      _legacyUi = true;
    }
    _resolved = true;
  }
}
