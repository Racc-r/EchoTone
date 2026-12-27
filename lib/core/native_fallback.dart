import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';

import '../ui/echo_ui.dart';

/// 原生通道（MethodChannel / FFI）不可用时的统一 Flutter 弹窗兜底。
///
/// 不使用原生 AlertDialog；弹窗样式与更新公告弹窗保持一致，单按钮关闭，
/// 同一时刻只允许一个兜底弹窗，避免通道异常时反复刷屏。
class NativeFallback {
  NativeFallback._();

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  /// 全局 MIUIX Snackbar 队列；各页面 Scaffold 复用同一 Host。
  static final MiuixSnackbarHostState snackbarHostState =
      MiuixSnackbarHostState();

  /// 所有页面统一挂载同一个 MIUIX Snackbar Host。
  static Widget buildSnackbarHost() {
    return MiuixSnackbarHost(
      state: snackbarHostState,
      builder: snackbarBuilder,
    );
  }

  static bool _dialogShowing = false;

  /// 全局提示入口：统一使用 MIUIX Snackbar 作为 Toast 反馈样式。
  static Future<void> showMessage(
    String message, {
    String? actionLabel,
    VoidCallback? onAction,
  }) async {
    final text = message.trim();
    if (text.isEmpty) return;
    final result = await snackbarHostState.showSnackbar(
      text,
      actionLabel: actionLabel,
    );
    if (result == MiuixSnackbarResult.actionPerformed) {
      onAction?.call();
    }
  }

  /// 判断异常是否为原生插件/通道未注册（MissingPluginException）。
  static bool isMissingPlugin(Object error) => error is MissingPluginException;

  /// 弹出兜底提示；无可用导航上下文或已有弹窗展示时直接忽略。
  static void report(String title, String message) {
    final context = navigatorKey.currentContext;
    if (context == null || _dialogShowing) return;
    _dialogShowing = true;
    showEchoAlertDialog(
      context,
      title: title,
      message: message,
      actionText: '我知道了',
      icon: Icons.warning_amber_outlined,
    ).whenComplete(() => _dialogShowing = false);
  }

  /// 全局 Toast 反馈统一使用 MIUIX Snackbar 毛玻璃卡片样式。
  static Widget snackbarBuilder(BuildContext context, MiuixSnackbarData data) {
    return MiuixSnackbar(
      data: data,
      blurSigma: 30,
      blurBackgroundAlpha: 0.55,
    );
  }
}
