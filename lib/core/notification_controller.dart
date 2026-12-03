import 'package:flutter/services.dart';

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
    } catch (_) {}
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
