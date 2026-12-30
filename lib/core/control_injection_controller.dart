import 'dart:io';

import 'package:flutter/services.dart';

import '../remote/control_event.dart';
import 'native_fallback.dart';

/// 被控端原生触摸注入桥接。
class ControlInjectionController {
  ControlInjectionController._();

  static final ControlInjectionController instance =
      ControlInjectionController._();

  static const MethodChannel _channel =
      MethodChannel('com.qikexing.echotone/control_injection');

  Future<bool> isAccessibilityEnabled() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('isAccessibilityEnabled') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<void> openAccessibilitySettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openAccessibilitySettings');
    } catch (error) {
      if (!NativeFallback.isMissingPlugin(error)) return;
      NativeFallback.report(
        '无障碍通道不可用',
        '当前应用未接入原生无障碍服务，远程触控注入可能无法使用。请重启应用或检查安装完整性。',
      );
    }
  }

  Future<void> inject(ControlEvent event) async {
    if (!Platform.isAndroid) return;
    try {
      final payload = <String, dynamic>{
        'action': event.action.wireName,
        'x': event.x,
        'y': event.y,
        'timestampMs': event.timestampMs,
        if (event.previous != null)
          'previous': <String, dynamic>{
            'x': event.previous!.x,
            'y': event.previous!.y,
          },
      };
      await _channel.invokeMethod<void>('inject', payload);
    } catch (_) {
      // 注入失败不阻断会话；错误由原生日志通道记录。
    }
  }
}
