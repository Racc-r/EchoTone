import 'dart:async';

import 'package:flutter/services.dart';

class BugReportController {
  BugReportController._();

  static final BugReportController instance = BugReportController._();

  static const String _channelName = 'com.example.remotecontrol/bug_report';
  static const int _maxLogs = 200;

  final MethodChannel _channel = const MethodChannel(_channelName);
  final List<String> _logs = <String>[];
  bool _dialogShowing = false;

  void log(String message) {
    final time = DateTime.now();
    _logs.add('${_formatTime(time)} $message');
    if (_logs.length > _maxLogs) {
      _logs.removeRange(0, _logs.length - _maxLogs);
    }
  }

  void recordError(
    Object error,
    StackTrace? stack, {
    String? context,
  }) {
    final prefix = context == null ? '' : '[$context] ';
    log('${prefix}ERROR: $error');
    if (stack != null && stack.toString().trim().isNotEmpty) {
      log(stack.toString());
    }
    unawaited(showFeedback(message: '应用遇到异常，运行日志已附带在反馈弹窗中。'));
  }

  String get logs => _logs.join('\n');

  Future<void> showFeedback({
    String title = '遇到问题？',
    String message = '',
  }) async {
    if (_dialogShowing) return;
    _dialogShowing = true;
    try {
      await _channel.invokeMethod<bool>(
        'showFeedback',
        <String, Object?>{'title': title, 'message': message, 'logs': logs},
      );
    } on PlatformException {
    } on Object catch (error) {
      log('反馈弹窗通道异常：$error');
    } finally {
      _dialogShowing = false;
    }
  }

  String _formatTime(DateTime time) {
    String two(int value) => value.toString().padLeft(2, '0');
    return '${two(time.hour)}:${two(time.minute)}:${two(time.second)}';
  }
}
