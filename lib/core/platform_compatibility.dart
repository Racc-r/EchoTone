import 'dart:io';

import 'device_info.dart';

/// Android 15 对应的 API 级别。低于该级别时启用标准 Material 降级界面，
/// 避开旧版 MIUIX / 玻璃规范组件在部分 Android 13 机型上的显示异常。
const int android15SdkInt = 35;

bool useLegacyMaterialUi(int sdkInt) => sdkInt < android15SdkInt;

/// 运行时平台兼容开关。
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
