import 'dart:io';

import 'device_info.dart';

/// Android 15 对应的 API 级别。低于该级别时启用标准 Material 降级界面，
/// 避开旧版 MIUIX / 玻璃规范组件在部分 Android 13 机型上的显示异常。
const int android15SdkInt = 35;

/// API 级别低于 Android 15 时使用标准 Material 降级界面。
bool useLegacyMaterialUi(int sdkInt) => sdkInt < android15SdkInt;

/// 判断是否保留 MIUI / HyperOS 当前设计；其他系统进入新分支 Flutter 占位界面。
bool detectUsesCurrentSystemUi(SystemDeviceProfile profile) {
  if (profile.isZircon) return false;
  return profile.isMiuiOrHyperOs;
}

/// 运行时平台兼容开关。
///
/// 初始化前若运行在 Android 上，先按降级界面处理，避免低版本机型首屏短暂使用
/// 不兼容的玻璃或悬浮导航；非 Android 平台始终使用当前界面。
class PlatformCompatibility {
  PlatformCompatibility._();

  static final PlatformCompatibility instance = PlatformCompatibility._();

  bool _resolved = false;
  bool _legacyUi = false;
  bool _usesCurrentSystemUi = true;
  SystemDeviceProfile? _systemProfile;

  /// 是否启用标准 Material 降级导航与纯色面板。
  bool get legacyUi {
    if (!Platform.isAndroid) return false;
    return !_resolved || _legacyUi;
  }

  /// 是否保留 MIUI / HyperOS 当前设计。
  bool get usesCurrentSystemUi => !_resolved || _usesCurrentSystemUi;

  /// 是否进入新分支对应的其他系统 Flutter 占位界面。
  bool get usesOtherSystemUi => !usesCurrentSystemUi;

  /// 供占位界面展示的识别原因，便于后续新分支接入时核对机型与系统信息。
  String get systemUiReason {
    final profile = _systemProfile;
    if (profile == null) return '系统信息尚未初始化，暂使用当前界面。';
    if (profile.isZircon) return '机型代号 Zircon：进入其他系统占位界面。';
    if (profile.isMiuiOrHyperOs) return '识别为 MIUI / HyperOS：使用当前界面。';
    return '未识别为 MIUI / HyperOS：进入其他系统占位界面。';
  }

  Future<void> ensureInitialized() async {
    if (!Platform.isAndroid) {
      _resolved = true;
      return;
    }

    try {
      final info = await DeviceInfoController.instance.getPlatformInfo();
      _legacyUi = useLegacyMaterialUi(info.sdkInt);
      _systemProfile = await DeviceInfoController.instance.getSystemProfile();
      _usesCurrentSystemUi = detectUsesCurrentSystemUi(_systemProfile!);
    } catch (_) {
      // 通道不可用时保守降级，优先保证旧机型界面可正常显示。
      _legacyUi = true;
      _usesCurrentSystemUi = true;
    }
    _resolved = true;
  }
}
