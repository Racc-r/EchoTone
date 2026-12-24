import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

import '../ui/echo_ui.dart';
import 'native_fallback.dart';

class _LogEntry {
  const _LogEntry(this.time, this.message);

  factory _LogEntry.fromJson(Map<String, dynamic> json) {
    return _LogEntry(
      DateTime.tryParse(json['t'] as String? ?? '') ?? DateTime.now(),
      json['m'] as String? ?? '',
    );
  }

  final DateTime time;
  final String message;

  String get display {
    final stamp = time.toIso8601String().substring(11, 19);
    return '[$stamp] $message';
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        't': time.toIso8601String(),
        'm': message,
      };
}

/// 收集应用运行日志，并在发生未捕获异常时弹出统一的问题反馈引导。
///
/// 日志同时保存在内存和应用私有目录的 JSONL 文件中。闪退发生后，用户下次
/// 启动仍可从文件中提取退出前 15 秒的操作、慢帧 trace 和异常信息。
class BugReportController with WidgetsBindingObserver {
  BugReportController._();

  static final BugReportController instance = BugReportController._();

  static const String _channelName = 'com.qikexing.echotone/bug_report';
  static const int _maxLogs = 1000;
  static const int _maxErrorLogs = 200;
  static const int _maxPerformanceLogs = 300;
  static const int _maxLanLogs = 500;
  static const int _maxUiLogs = 400;
  static const Duration _crashWindow = Duration(seconds: 15);

  final MethodChannel _channel = const MethodChannel(_channelName);
  final List<_LogEntry> _entries = <_LogEntry>[];
  final List<_LogEntry> _errorEntries = <_LogEntry>[];
  final List<_LogEntry> _performanceEntries = <_LogEntry>[];
  final List<_LogEntry> _lanEntries = <_LogEntry>[];
  final List<_LogEntry> _uiEntries = <_LogEntry>[];
  final List<String> _nativeCrashReports = <String>[];
  List<_LogEntry> _pendingExitTail = <_LogEntry>[];

  bool _dialogShowing = false;
  bool _initialized = false;
  IOSink? _sink;
  Timer? _flushTimer;

  static final RegExp _performancePattern = RegExp(
    r'\[TRACE\]|性能 trace|帧总耗时|慢帧|掉帧|jank|FrameTiming|buildDuration|rasterDuration',
    caseSensitive: false,
  );
  static final RegExp _lanPattern = RegExp(
    r'局域网|组播|广播|UDP|TCP|mDNS|Socket|socket|控制通道|控制会话|控制连接|'
    r'投屏通道|投屏画面|发现监听|发现广播|endpoint|LAN|Lan|lan|RemoteService|'
    r'ShareSession|ControlSession|配对|连接确认|连接超时|连接断开|重连',
    caseSensitive: false,
  );
  static final RegExp _uiPattern = RegExp(
    r'FlutterError|RenderFlex|overflow|layout|布局|渲染|动画|UI|界面|页面跳转|'
    r'帧总耗时|光栅|构建耗时|屏幕帧|解码|弹窗|转场|尺寸|溢出|painted|FrameTiming',
    caseSensitive: false,
  );

  /// 最近日志文本，供复制、分享和反馈提交使用。
  String get logs => _formatEntries(_entries).join('\n');

  List<String> get logLines =>
      _entries.map((entry) => entry.display).toList(growable: false);

  List<String> get errorLogs =>
      _errorEntries.map((entry) => entry.display).toList(growable: false);

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    WidgetsBinding.instance.addObserver(this);

    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/echotone_runtime_logs.jsonl');

      if (await file.exists()) {
        final previousEntries = <_LogEntry>[];
        var endedNormally = false;
        for (final line in await file.readAsLines()) {
          if (line.trim().isEmpty) continue;
          try {
            final entry = _LogEntry.fromJson(jsonDecode(line) as Map<String, dynamic>);
            if (entry.message == '[SESSION] end') {
              endedNormally = true;
              continue;
            }
            previousEntries.add(entry);
          } catch (_) {
            // 损坏的单行不影响后续日志读取。
          }
        }

        if (!endedNormally && previousEntries.isNotEmpty) {
          final cutoff = DateTime.now().subtract(_crashWindow);
          _pendingExitTail = previousEntries
              .where((entry) => entry.time.isAfter(cutoff))
              .toList();
        }

        final previousFile =
            File('${directory.path}/echotone_runtime_logs.previous.jsonl');
        if (await previousFile.exists()) {
          await previousFile.delete();
        }
        await file.rename(previousFile.path);
      }

      _sink = file.openWrite(mode: FileMode.append);
      _writeRaw(_LogEntry(DateTime.now(), '[SESSION] start'));
      await _sink?.flush();

      try {
        final nativeCrash =
            await _channel.invokeMethod<String>('consumeNativeCrashLogs');
        if (nativeCrash != null && nativeCrash.trim().isNotEmpty) {
          _nativeCrashReports.add(nativeCrash.trim());
        }
      } catch (_) {
        // 旧版本原生通道没有该方法时忽略，Dart 侧日志仍可使用。
      }
    } catch (_) {
      // 日志落盘失败不能影响应用启动。
    }
  }

  Future<void> markSessionEnd() async {
    try {
      _writeRaw(_LogEntry(DateTime.now(), '[SESSION] end'));
      await _sink?.flush();
    } catch (_) {}
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      unawaited(markSessionEnd());
    }
  }

  /// 开始记录 Flutter 帧耗时，作为卡顿/掉帧反馈的性能 trace 来源。
  void startPerformanceMonitoring() {
    WidgetsBinding.instance.addTimingsCallback((timings) {
      for (final timing in timings) {
        final totalMs = timing.totalSpan.inMicroseconds / 1000;
        if (totalMs < 16) continue;
        final buildMs = timing.buildDuration.inMicroseconds / 1000;
        final rasterMs = timing.rasterDuration.inMicroseconds / 1000;
        final vsyncMs = timing.vsyncOverhead.inMicroseconds / 1000;
        log(
          '[TRACE][FRAME] total=${totalMs.toStringAsFixed(1)}ms '
          'build=${buildMs.toStringAsFixed(1)}ms '
          'raster=${rasterMs.toStringAsFixed(1)}ms '
          'vsyncOverhead=${vsyncMs.toStringAsFixed(1)}ms',
        );
      }
    });
  }

  void log(String message) {
    final entry = _LogEntry(DateTime.now(), message);
    _addEntry(entry);
    debugPrint(entry.display);
    unawaited(_persist(entry));
  }

  void _addEntry(_LogEntry entry) {
    _entries.add(entry);
    _trim(_entries, _maxLogs);

    if (_performancePattern.hasMatch(entry.message)) {
      _performanceEntries.add(entry);
      _trim(_performanceEntries, _maxPerformanceLogs);
    }
    if (_lanPattern.hasMatch(entry.message)) {
      _lanEntries.add(entry);
      _trim(_lanEntries, _maxLanLogs);
    }
    if (_uiPattern.hasMatch(entry.message)) {
      _uiEntries.add(entry);
      _trim(_uiEntries, _maxUiLogs);
    }
  }

  void _trim(List<_LogEntry> entries, int max) {
    if (entries.length > max) {
      entries.removeRange(0, entries.length - max);
    }
  }

  void _writeRaw(_LogEntry entry) {
    try {
      _sink?.write('${jsonEncode(entry.toJson())}\n');
    } catch (_) {}
  }

  Future<void> _persist(_LogEntry entry) async {
    if (_sink == null) return;
    _writeRaw(entry);
    _flushTimer?.cancel();
    _flushTimer = Timer(const Duration(milliseconds: 250), () {
      unawaited(_sink?.flush());
    });
  }

  /// 记录异常并弹出统一的自带弹窗反馈引导。
  void recordError(
    Object error,
    StackTrace? stack, {
    String? context,
  }) {
    final prefix = context == null ? '' : '[$context] ';
    final stackText = stack?.toString().trim() ?? '';
    final message = '$prefix ERROR: $error'
        '${stackText.isEmpty ? '' : '\n$stackText'}';
    final entry = _LogEntry(DateTime.now(), message);

    _entries.add(entry);
    _trim(_entries, _maxLogs);
    _errorEntries.add(entry);
    _trim(_errorEntries, _maxErrorLogs);
    if (_uiPattern.hasMatch(message)) {
      _uiEntries.add(entry);
      _trim(_uiEntries, _maxUiLogs);
    }

    debugPrint(entry.display);
    unawaited(() async {
      _writeRaw(entry);
      await _sink?.flush();
    }());
    unawaited(showAutoFeedback());
  }

  /// 按反馈分类提取相关日志。
  List<String> logsMatching(List<RegExp> patterns, {int maxLines = 160}) {
    final matched = _entries.where((entry) {
      return patterns.any((pattern) => pattern.hasMatch(entry.message));
    }).toList();
    if (matched.length <= maxLines) return _formatEntries(matched);
    return _formatEntries(matched.sublist(matched.length - maxLines));
  }

  /// 反馈页按分类生成日志文本。每个分类都保留可提交的上下文，避免只抓到
  /// 一条启动日志或因为关键词不匹配而显示为空。
  List<String> logsForCategory(String categoryId) {
    switch (categoryId) {
      case 'popup':
        return logsForPopup();
      case 'lag':
        return _lagLogs();
      case 'ui':
        return _uiLogs();
      case 'crash':
        return _crashLogs();
      case 'lan':
        return _lanLogs();
      default:
        return _recentContext();
    }
  }

  List<String> _lagLogs() {
    final result = <String>[
      '# 卡顿性能 trace（慢帧阈值 16ms）',
    ];
    if (_performanceEntries.isEmpty) {
      result.add('# 本次未捕获到慢帧 trace，以下为最近 15 秒运行日志。');
    } else {
      result.addAll(_formatEntries(_performanceEntries));
    }
    result
      ..add('# 卡顿前后 15 秒操作与异常上下文')
      ..addAll(_formatEntries(_recentEntries(_crashWindow, max: 120)));
    return _capLines(result, 280);
  }

  List<String> _uiLogs() {
    final result = <String>[
      '# 动画/UI/渲染/布局异常日志',
    ];
    if (_uiEntries.isEmpty) {
      result.add('# 本次未捕获到明确的 UI/渲染异常，以下为最近 15 秒界面与帧日志。');
    } else {
      result.addAll(_formatEntries(_uiEntries));
    }
    result
      ..add('# UI 问题前后 15 秒操作上下文')
      ..addAll(_formatEntries(_recentEntries(_crashWindow, max: 120)));
    return _capLines(result, 280);
  }

  List<String> _crashLogs() {
    final result = <String>[];
    if (_nativeCrashReports.isNotEmpty) {
      result
        ..add('# 原生崩溃栈')
        ..addAll(_nativeCrashReports);
    }

    result
      ..add('# Dart/Flutter 异常栈')
      ..addAll(_formatEntries(_errorEntries));

    final exitTail = _pendingExitTail.isNotEmpty
        ? _pendingExitTail
        : _recentEntries(_crashWindow, max: 160);
    result
      ..add('# 退出前 15 秒操作、卡顿 trace 与连接状态')
      ..addAll(_formatEntries(exitTail));

    if (_errorEntries.isEmpty && _nativeCrashReports.isEmpty) {
      result.insert(
        0,
        '# 未捕获到 Dart 异常栈；可能是原生崩溃、系统回收或进程被直接结束。'
        '以下为退出前可保留的运行日志。',
      );
    }
    return _capLines(result, 320);
  }

  List<String> _lanLogs() {
    final result = <String>[
      '# 局域网发现、连接与控制通道日志',
    ];
    if (_lanEntries.isEmpty) {
      result.add('# 本次未捕获到局域网专项日志，以下为最近 15 秒运行日志。');
    } else {
      result.addAll(_formatEntries(_lanEntries));
    }
    result
      ..add('# 局域网问题前后 15 秒上下文')
      ..addAll(_formatEntries(_recentEntries(_crashWindow, max: 120)));
    return _capLines(result, 300);
  }

  List<String> _recentContext() {
    final entries = _recentEntries(const Duration(seconds: 30), max: 180);
    return <String>[
      '# 最近运行日志',
      ..._formatEntries(entries),
    ];
  }

  List<_LogEntry> _recentEntries(
    Duration window, {
    RegExp? pattern,
    int max = 160,
  }) {
    final cutoff = DateTime.now().subtract(window);
    final matched = _entries.where((entry) {
      if (entry.time.isBefore(cutoff)) return false;
      return pattern == null || pattern.hasMatch(entry.message);
    }).toList();
    if (matched.length <= max) return matched;
    return matched.sublist(matched.length - max);
  }

  List<String> _formatEntries(Iterable<_LogEntry> entries) {
    return entries.map((entry) => entry.display).toList();
  }

  List<String> _capLines(List<String> lines, int max) {
    if (lines.length <= max) return lines;
    return lines.sublist(lines.length - max);
  }

  /// 自带弹窗优先使用异常兜底记录；没有异常栈时回退到最近运行日志。
  List<String> logsForPopup() {
    if (_errorEntries.isNotEmpty) return _formatEntries(_errorEntries);
    if (_entries.length <= 160) return _formatEntries(_entries);
    return _formatEntries(_entries.sublist(_entries.length - 160));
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

/// 记录页面跳转，供 UI/动画问题和闪退前操作日志使用。
class BugReportNavigatorObserver extends NavigatorObserver {
  @override
  void didPush(Route<dynamic>? route, Route<dynamic>? previousRoute) {
    BugReportController.instance.log(
      '页面跳转：${_routeName(previousRoute)} -> ${_routeName(route)}',
    );
  }

  @override
  void didPop(Route<dynamic>? route, Route<dynamic>? previousRoute) {
    BugReportController.instance.log(
      '页面返回：${_routeName(route)} -> ${_routeName(previousRoute)}',
    );
  }

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    BugReportController.instance.log(
      '页面替换：${_routeName(oldRoute)} -> ${_routeName(newRoute)}',
    );
  }

  String _routeName(Route<dynamic>? route) {
    final name = route?.settings.name;
    if (name != null && name.trim().isNotEmpty) return name;
    return route?.runtimeType.toString() ?? 'unknown';
  }
}
