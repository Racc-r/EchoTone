import 'dart:async';

import 'package:flutter/services.dart';

/// 异常与运行日志收集，并通过安卓原生对话框承载反馈入口。
///
/// 日志保留最近一段环形缓冲；弹窗展示摘要，复制/分享时带出完整日志。
class BugReportController {
  BugReportController._();

  static final BugReportController instance = BugReportController._();

  static const String _channelName = 'com.example.remotecontrol/bug_report';
  static const int _maxLogs = 200;

  final MethodChannel _channel = const MethodChannel(_channelName);
  final List<String> _logs = <String>[];
  bool _dialogShowing = false;

  /// 记录一条普通运行日志。
  void log(String message) {
    final time = DateTime.now();
    _logs.add('${_formatTime(time)} $message');
    if (_logs.length > _maxLogs) {
      _logs.removeRange(0, _logs.length - _maxLogs);
    }
  }

  /// 记录异常并弹出反馈对话框。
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
    unawaited(
      showFeedback(
        message: '应用遇到异常，运行日志已附带在反馈弹窗中。',
      ),
    );
  }

  /// 最近日志文本，供复制、分享和原生弹窗使用。
  String get logs => _logs.join('\n');

  /// 显示安卓原生反馈对话框。
  Future<void> showFeedback({
    String title = '遇到问题？',
    String message = '',
  }) async {
    if (_dialogShowing) return;
    _dialogShowing = true;
    try {
      await _channel.invokeMethod<bool>(
        'showFeedback',
        <String, Object?>{
          'title': title,
          'message': message,
          'logs': logs,
        },
      );
    } on PlatformException {
      // 测试环境、桌面环境或原生通道未就绪时，不阻断应用主流程。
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
