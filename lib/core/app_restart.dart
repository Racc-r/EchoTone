import 'package:flutter/services.dart';

/// 真正的应用重启（不是仅退出到桌面）。原生侧会启动新的启动 Activity 并结束旧任务。
class AppRestart {
  AppRestart._();

  static const MethodChannel _channel =
      MethodChannel('com.qikexing.echotone/app_info');

  static Future<bool> restart() async {
    try {
      final result = await _channel.invokeMethod<bool>('restartApp');
      return result == true;
    } catch (_) {
      return false;
    }
  }
}
