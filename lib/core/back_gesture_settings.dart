import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'back_gesture_store.dart';
import 'platform_compatibility.dart';

/// 预测性返回手势的设置状态与 Android 导航模式检测。
class BackGestureSettings extends ChangeNotifier {
  BackGestureSettings._({BackGestureStore? store})
      : _store = store ?? BackGestureStore();

  @visibleForTesting
  BackGestureSettings.test({BackGestureStore? store})
      : this._(store: store);

  static final BackGestureSettings instance = BackGestureSettings._();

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

  bool get enabled => _enabled;

  bool get isEnabled =>
      _enabled &&
      isGestureNavigation &&
      isPredictiveBackSupported &&
      !PlatformCompatibility.instance.legacyUi;

  bool get showSwitch =>
      isGestureNavigation &&
      isPredictiveBackSupported &&
      !PlatformCompatibility.instance.legacyUi;

  bool get isGestureNavigation => _isAndroid && _gestureNavigation;

  bool get isPredictiveBackSupported => _isAndroid && (_sdkInt ?? 0) >= 33;

  int? get navigationMode => _navigationMode;

  int? get sdkInt => _sdkInt;

  Future<void> initialize() async {
    _enabled = await _store.loadEnabled();
    await refreshNavigationMode();
    _initialized = true;
    notifyListeners();
    await _syncFrameworkHandlesBack();
  }

  Future<void> refreshNavigationMode() async {
    if (!_isAndroid) {
      await _resetForNonAndroid();
      return;
    }

    var gestureNavigation = false;
    int? navigationMode;
    int? sdkInt;
    try {
      final result =
          await _channel.invokeMapMethod<String, Object?>('getNavigationMode');
      navigationMode =
          result?['navigationMode'] is int ? result!['navigationMode'] as int : null;
      sdkInt = result?['sdkInt'] is int ? result!['sdkInt'] as int : null;
      gestureNavigation = result?['gestureNavigation'] == true;
    } catch (_) {
      // 通道不可用、系统设置读取失败或 ROM 限制时，按不支持处理。
    }

    _navigationMode = navigationMode;
    _sdkInt = sdkInt;
    _gestureNavigation = gestureNavigation;
    await _disableWhenUnsupported();
    notifyListeners();
    await _syncFrameworkHandlesBack();
  }

  Future<void> _resetForNonAndroid() async {
    _gestureNavigation = false;
    _navigationMode = null;
    _sdkInt = null;
    if (_enabled) {
      _enabled = false;
      await _store.saveEnabled(false);
    }
    notifyListeners();
    await _syncFrameworkHandlesBack();
  }

  Future<void> _disableWhenUnsupported() async {
    if (_gestureNavigation && isPredictiveBackSupported) return;
    if (!_enabled) return;
    _enabled = false;
    await _store.saveEnabled(false);
  }

  Future<void> _syncFrameworkHandlesBack() async {
    if (isEnabled) {
      // 开启后由 MaterialApp.onNavigationNotification 按路由同步返回接管状态。
      return;
    }
    try {
      await SystemNavigator.setFrameworkHandlesBack(true);
    } catch (_) {
      // 引擎尚未就绪或平台不支持时，由 MaterialApp.onNavigationNotification 兜底。
    }
  }

  Future<void> setEnabled(bool value) async {
    final effectiveValue =
        value && isGestureNavigation && isPredictiveBackSupported;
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
