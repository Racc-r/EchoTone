import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../ui/echo_ui.dart';
import 'native_fallback.dart';

/// 收集应用运行日志，并在发生未捕获异常时弹出统一的问题反馈引导。
///
/// 日志只保存在当前进程内存中；用户点击“生成日志”后通过原生通道复制到
/// 剪贴板，再由反馈页提交到后端。
class BugReportController {
  BugReportController._();

  static final BugReportController instance = BugReportController._();

  static const String _channelName = 'com.qikexing.echotone/bug_report';
  static const int _maxLogs = 240;
  static const int _maxErrorLogs = 120;

  final MethodChannel _channel = const MethodChannel(_channelName);
  final List<String> _logs = <String>[];
  final List<String> _errorLogs = <String>[];
  bool _dialogShowing = false;
  DateTime? _lastPerformanceLogAt;

  /// 最近日志文本，供复制、分享和反馈提交使用。
  String get logs => _logs.join('\n');

  List<String> get logLines => List<String>.unmodifiable(_logs);

  List<String> get errorLogs => List<String>.unmodifiable(_errorLogs);

  /// 开始记录 Flutter 帧耗时，作为卡顿/掉帧反馈的性能 trace 来源。
  void startPerformanceMonitoring() {
    WidgetsBinding.instance.addTimingsCallback((timings) {
      final now = DateTime.now();
      if (_lastPerformanceLogAt != null &&
          now.difference(_lastPerformanceLogAt!) < const Duration(seconds: 1)) {
        return;
      }
      for (final timing in timings) {
        final totalMs = timing.totalSpan.inMilliseconds;
        if (totalMs < 24) continue;
        _lastPerformanceLogAt = now;
        log(
          '性能记录：帧总耗时 ${totalMs}ms，'
          '构建耗时 ${timing.buildDuration.inMilliseconds}ms，'
          '光栅耗时 ${timing.rasterDuration.inMilliseconds}ms',
        );
        break;
      }
    });
  }

  void log(String message) {
    final stamp = DateTime.now().toIso8601String().substring(11, 19);
    final line = '[$stamp] $message';
    _logs.add(line);
    if (_logs.length > _maxLogs) {
      _logs.removeRange(0, _logs.length - _maxLogs);
    }
    debugPrint(line);
  }

  /// 记录异常并弹出统一的自带弹窗反馈引导。
  void recordError(
    Object error,
    StackTrace? stack, {
    String? context,
  }) {
    final prefix = context == null ? '' : '[$context] ';
    final stackText = stack?.toString().trim() ?? '';
    final line = '$prefix ERROR: $error'
        '${stackText.isEmpty ? '' : '\n$stackText'}';
    _logs.add(line);
    if (_logs.length > _maxLogs) {
      _logs.removeRange(0, _logs.length - _maxLogs);
    }
    _errorLogs.add(line);
    if (_errorLogs.length > _maxErrorLogs) {
      _errorLogs.removeRange(0, _errorLogs.length - _maxErrorLogs);
    }
    debugPrint(line);
    unawaited(showAutoFeedback());
  }

  /// 按反馈分类提取相关日志。匹配不到时返回空列表，避免把无关日志误标为该类问题。
  List<String> logsMatching(List<RegExp> patterns, {int maxLines = 160}) {
    final matched = _logs.where((line) {
      return patterns.any((pattern) => pattern.hasMatch(line));
    }).toList();
    if (matched.length <= maxLines) return matched;
    return matched.sublist(matched.length - maxLines);
  }

  /// 自带弹窗优先使用异常兜底记录；没有异常栈时回退到最近运行日志。
  List<String> logsForPopup() {
    if (_errorLogs.isNotEmpty) return _errorLogs;
    if (_logs.length <= 160) return _logs;
    return _logs.sublist(_logs.length - 160);
  }

  Future<String> copyLogs([String? logs]) async {
    final text = logs?.trim().isNotEmpty == true ? logs!.trim() : this.logs;
    try {
      await _channel.invokeMethod<void>('copyLogs', <String, dynamic>{
        'logs': text,
      });
    } on PlatformException {
      await Clipboard.setData(ClipboardData(text: text));
    } on MissingPluginException {
      await Clipboard.setData(ClipboardData(text: text));
    }
    return text;
  }

  Future<void> showAutoFeedback() async {
    if (_dialogShowing) return;
    final context = NativeFallback.navigatorKey.currentContext;
    if (context == null || !context.mounted) return;
    _dialogShowing = true;
    try {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        animationStyle: AnimationStyle.noAnimation,
        builder: (dialogContext) {
          return EchoDialogScaffold(
            icon: Icons.error_outline_rounded,
            title: '您可能遇到了一些问题',
            content: const EchoText(
              '您可能在使用软件的过程中遇到了一些问题，请您点击底部“生成日志”按钮，'
              '将问题日志复制到剪贴板中，并在「设置-问题反馈-提交自带弹窗日志」中，'
              '提交您遇到的自带弹窗的问题日志。',
              color: null,
              fontSize: EchoDialogSpec.messageFontSize,
              height: 1.45,
            ),
            actions: EchoDialogScaffold.fullWidthAction(
              dialogContext,
              label: '生成日志',
              onPressed: () async {
                await copyLogs(logsForPopup().join('\n'));
                if (!dialogContext.mounted) return;
                Navigator.of(dialogContext).pop();
                NativeFallback.showMessage('问题日志已生成并复制');
              },
            ),
          );
        },
      );
    } finally {
      _dialogShowing = false;
    }
  }

  /// 旧入口保留为统一异常弹窗；设置页新入口直接跳转反馈二级页。
  Future<void> showFeedback({
    String title = '遇到问题？',
    String message = '',
  }) async {
    await showAutoFeedback();
  }
}
