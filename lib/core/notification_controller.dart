import 'package:flutter/services.dart';

import 'native_fallback.dart';

/// 分享消息的本地系统通知。
class NotificationController {
  NotificationController._();

  static final NotificationController instance = NotificationController._();

  static const MethodChannel _channel =
      MethodChannel('com.qikexing.echotone/notification');

  Future<void> showShareMessage({
    required String peer,
    required String preview,
  }) async {
    try {
      await _channel.invokeMethod<void>('showShareMessage', <String, Object?>{
        'peer': peer,
        'preview': preview,
      });
    } catch (error) {
      if (!NativeFallback.isMissingPlugin(error)) return;
      NativeFallback.report(
        '通知通道不可用',
        '当前应用未接入原生通知服务，后台收到分享消息时可能无法推送通知。',
      );
    }
  }

  Future<bool> getInitialOpenShare() async {
    try {
      return await _channel.invokeMethod<bool>('initialOpenShare') ?? false;
    } catch (_) {
      return false;
    }
  }
}
