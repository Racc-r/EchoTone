import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';

import '../ui/echo_ui.dart';

/// 原生通道不可用时的统一 Flutter 弹窗兜底。
class NativeFallback {
  NativeFallback._();

  static final GlobalKey<NavigatorState> navigatorKey =
      GlobalKey<NavigatorState>();

  /// 全局 Miuix Snackbar 队列；各页面 Scaffold 复用同一 Host。
  static final MiuixSnackbarHostState snackbarHostState =
      MiuixSnackbarHostState();

  static bool _dialogShowing = false;

  static Widget buildSnackbarHost() {
    return MiuixSnackbarHost(
      state: snackbarHostState,
      builder: snackbarBuilder,
    );
  }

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

  static Widget snackbarBuilder(BuildContext context, MiuixSnackbarData data) {
    return MiuixSnackbar(
      data: data,
      blurSigma: 30,
      blurBackgroundAlpha: 0.55,
    );
  }
}
