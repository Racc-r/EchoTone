import 'package:flutter/services.dart';

/// 分享消息的本地系统通知。
///
/// 应用退到后台或屏幕关闭时，收到局域网文本/文件消息后通过 Android 通知栏推送；
/// 原生通道不可用时静默降级，不影响局域网会话本身。
class NotificationController {
  NotificationController._();

  static final NotificationController instance = NotificationController._();

  static const MethodChannel _channel = MethodChannel(
    'com.example.remotecontrol/notification',
  );

  Future<void> showShareMessage({
    required String peer,
    required String preview,
  }) async {
    try {
      await _channel.invokeMethod<void>('showShareMessage', <String, Object?>{
        'peer': peer,
        'preview': preview,
      });
    } catch (_) {
      // 通知通道初始化失败时不阻断聊天消息收发。
    }
  }

  Future<bool> getInitialOpenShare() async {
    try {
      final result = await _channel.invokeMethod<bool>('initialOpenShare');
      return result ?? false;
    } catch (_) {
      return false;
    }
  }
}
