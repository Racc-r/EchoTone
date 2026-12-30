import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'back_gesture_store.dart';

/// 预测性返回手势的设置状态与 Android 导航模式检测。
///
/// 产品口径：
/// - 开关只在 Android 全面屏手势导航下显示；
/// - 三键/两键等非全面屏手势模式隐藏开关，且功能强制关闭；
/// - 首次启动默认关闭，用户主动打开后才生效。
class BackGestureSettings extends ChangeNotifier {
  BackGestureSettings._({BackGestureStore? store})
      : _store = store ?? BackGestureStore();

  @visibleForTesting
  BackGestureSettings.test({BackGestureStore? store})
      : this._(store: store);

  static final BackGestureSettings instance =
      BackGestureSettings._();

  static const MethodChannel _channel =
      MethodChannel('com.qikexing.echotone/back_gesture');

  final BackGestureStore _store;

  @visibleForTesting
  bool debugIsAndroid = false;

  bool get _isAndroid => debugIsAndroid || Platform.isAndroid;

  bool _initialized = false;
  bool _enabled = false;
  bool _gestureNavigation = false;
  int? _navigationMode;
  int? _sdkInt;

  bool get initialized => _initialized;

  /// 用户在设置页看到的原始开关值。
  bool get enabled => _enabled;

  /// 实际允许生效的值：必须同时满足用户打开、全面屏手势导航和系统能力。
  bool get isEnabled =>
      _enabled && isGestureNavigation && isPredictiveBackSupported;

  /// 是否展示设置入口。
  bool get showSwitch => isGestureNavigation && isPredictiveBackSupported;

  bool get isGestureNavigation =>
      _isAndroid && _gestureNavigation;

  /// 预测性返回系统动画从 Android 13（API 33）开始提供。
  bool get isPredictiveBackSupported =>
      _isAndroid && (_sdkInt ?? 0) >= 33;

  int? get navigationMode => _navigationMode;

  int? get sdkInt => _sdkInt;

  Future<void> initialize() async {
    await _readPersisted();
    await refreshNavigationMode();
    _initialized = true;
    notifyListeners();
    await _syncFrameworkHandlesBack();
  }

  Future<void> _readPersisted() async {
    _enabled = await _store.loadEnabled();
  }

  Future<void> refreshNavigationMode() async {
    if (!_isAndroid) {
      _gestureNavigation = false;
      _navigationMode = null;
      _sdkInt = null;
      if (_enabled) {
        _enabled = false;
        await _store.saveEnabled(false);
      }
      notifyListeners();
      await _syncFrameworkHandlesBack();
      return;
    }

    bool gestureNavigation = false;
    int? navigationMode;
    int? sdkInt;
    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'getNavigationMode',
      );
      navigationMode = result?['navigationMode'] is int
          ? result!['navigationMode'] as int
          : null;
      sdkInt = result?['sdkInt'] is int
          ? result!['sdkInt'] as int
          : null;
      gestureNavigation = result?['gestureNavigation'] == true;
    } catch (_) {
      // 通道不可用、系统设置读取失败或 ROM 限制时，按不支持处理。
      gestureNavigation = false;
      navigationMode = null;
      sdkInt = null;
    }

    _navigationMode = navigationMode;
    _sdkInt = sdkInt;
    _gestureNavigation = gestureNavigation;

    if ((!_gestureNavigation || !isPredictiveBackSupported) && _enabled) {
      // 经典三键/两键导航或系统版本不支持时，不保留“已启用”的运行时状态。
      _enabled = false;
      await _store.saveEnabled(false);
    }

    notifyListeners();
    await _syncFrameworkHandlesBack();
  }

  Future<void> _syncFrameworkHandlesBack() async {
    if (isEnabled) {
      // 开启后不能在这里全局把返回交给系统：二级页仍需由 Flutter 框架接收
      // 预测返回事件并驱动路由转场。具体由 MaterialApp.onNavigationNotification
      // 按当前 Navigator 栈和 PopScope 状态逐路由同步。
      return;
    }

    try {
      // 关闭时强制 Flutter 接管返回，避免系统在二级页直接执行普通返回。
      await SystemNavigator.setFrameworkHandlesBack(true);
    } catch (_) {
      // 引擎尚未就绪或当前平台不支持时，由 MaterialApp.onNavigationNotification 兜底。
    }
  }

  Future<void> setEnabled(bool value) async {
    final canEnable = isGestureNavigation && isPredictiveBackSupported;
    final effectiveValue = value && canEnable;
    if (_enabled == effectiveValue) {
      notifyListeners();
      return;
    }

    _enabled = effectiveValue;
    await _store.saveEnabled(_enabled);
    notifyListeners();
    await _syncFrameworkHandlesBack();
  }
}
