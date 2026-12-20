import 'dart:io';

import 'package:flutter/services.dart';

import '../remote/control_event.dart';
import 'native_fallback.dart';

/// 被控端原生触摸注入桥接。
///
/// Dart 侧只把归一化控制事件交给原生通道；实际 `dispatchGesture` 由 Android
/// 无障碍服务执行。坐标换算在原生层按当前屏幕宽高、方向与可用区域完成，
/// Dart 不缓存固定像素尺寸，避免横屏、旋转或分屏后偏移。
class ControlInjectionController {
  ControlInjectionController._();

  static final ControlInjectionController instance =
      ControlInjectionController._();

  static const MethodChannel _channel = MethodChannel(
    'com.qikexing.echotone/control_injection',
  );

  /// 无障碍服务是否已在系统设置中开启。
  Future<bool> isAccessibilityEnabled() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('isAccessibilityEnabled') ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// 打开系统无障碍设置页，引导用户手动开启本应用的无障碍服务。
  Future<void> openAccessibilitySettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openAccessibilitySettings');
    } catch (error) {
      if (NativeFallback.isMissingPlugin(error)) {
        NativeFallback.report(
          '无障碍通道不可用',
          '当前应用未接入原生无障碍服务，远程触控注入可能无法使用。请重启应用或检查安装完整性。',
        );
      }
    }
  }

  /// 把一条触控事件交给原生注入；未开启无障碍或通道不可用时静默返回。
  Future<void> inject(ControlEvent event) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('inject', <String, dynamic>{
        'action': event.action.wireName,
        'x': event.x,
        'y': event.y,
        'timestampMs': event.timestampMs,
        if (event.previous != null)
          'previous': <String, dynamic>{
            'x': event.previous!.x,
            'y': event.previous!.y,
          },
      });
    } catch (_) {
      // 注入失败不阻断会话；错误由原生日志通道记录。
    }
  }
}
