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
  static Future<void> showMessage(String message) async {
    final text = message.trim();
    if (text.isEmpty) return;
    await snackbarHostState.showSnackbar(text);
  }

  /// 判断异常是否为原生插件/通道未注册（MissingPluginException）。
  static bool isMissingPlugin(Object error) => error is MissingPluginException;

  /// 弹出兜底提示；无可用导航上下文或已有弹窗展示时直接忽略。
  static void report(String title, String message) {
    final context = navigatorKey.currentContext;
    if (context == null || _dialogShowing) return;
    _dialogShowing = true;
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (_) => NativeFallbackDialog(title: title, message: message),
    ).whenComplete(() => _dialogShowing = false);
  }

  /// 全局 Toast 反馈统一使用 MIUIX Snackbar 毛玻璃卡片样式。
  static Widget snackbarBuilder(
      BuildContext context, MiuixSnackbarData data) {
    return MiuixSnackbar(
      data: data,
      blurSigma: 30,
      blurBackgroundAlpha: 0.55,
    );
  }
}

/// 与更新公告同款的 Flutter 提示弹窗，非强制阅读。
class NativeFallbackDialog extends StatelessWidget {
  const NativeFallbackDialog({
    super.key,
    required this.title,
    required this.message,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final size = MediaQuery.sizeOf(context);
    return Dialog(
      insetPadding: const EdgeInsets.symmetric(
        horizontal: EchoUiSpec.spaceXl,
        vertical: EchoUiSpec.spaceXl,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(EchoDialogSpec.cornerRadius),
      ),
      child: EchoDialogTransition(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: EchoDialogSpec.maxWidth,
            maxHeight: size.height * EchoDialogSpec.maxHeightRatio,
          ),
          child: Padding(
            padding: EchoDialogSpec.insideMargin,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const EchoIcon(
                      icon: Icons.warning_amber_outlined,
                      size: EchoUiSpec.iconSizeCard,
                      selected: true,
                    ),
                    const SizedBox(width: EchoUiSpec.spaceMd),
                    Expanded(
                      child: EchoText(
                        title,
                        fontSize: EchoUiSpec.fontSizeTitle,
                        fontWeight: EchoUiSpec.fontWeightTitle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: EchoDialogSpec.titleMessageGap),
                Flexible(
                  child: SingleChildScrollView(
                    child: EchoText(
                      message,
                      color: colors.onSurfaceVariantSummary,
                    ),
                  ),
                ),
                const SizedBox(height: EchoDialogSpec.messageActionsGap),
                SizedBox(
                  width: double.infinity,
                  child: EchoButton(
                    hapticFeedback: false,
                    onPressed: () => Navigator.of(context).pop(),
                    colors: MiuixButtonDefaults.buttonColorsPrimary(context),
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        EchoText('我知道了'),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
