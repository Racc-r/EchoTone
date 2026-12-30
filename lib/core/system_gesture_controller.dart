import 'package:flutter/services.dart';

import 'bug_report.dart';

/// 全屏投屏页的系统手势避让。
class SystemGestureController {
  SystemGestureController._();

  static final SystemGestureController instance = SystemGestureController._();

  static const MethodChannel _channel =
      MethodChannel('com.qikexing.echotone/system_gesture');

  Future<bool> setFullscreenControl(bool enabled) async {
    try {
      final supported = await _channel.invokeMethod<bool>(
            'setFullscreenControl',
            <String, dynamic>{'enabled': enabled},
          ) ??
          false;
      final message = enabled
          ? (supported
              ? '全屏投屏系统手势排除区域已启用'
              : '当前系统不支持手势排除区域，已保留沉浸式投屏')
          : '全屏投屏系统手势排除区域已清除';
      BugReportController.instance.log(message);
      return supported;
    } on PlatformException catch (error) {
      BugReportController.instance.log(
        '全屏投屏系统手势排除设置失败：${error.message ?? error.code}',
      );
      return false;
    } catch (error) {
      BugReportController.instance.log('全屏投屏系统手势排除设置失败：$error');
      return false;
    }
  }
}
