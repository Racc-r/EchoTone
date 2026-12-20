import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';

import '../ui/echo_ui.dart';
import 'platform_compatibility.dart';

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

  static bool _dialogShowing = false;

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

  /// Snackbar 外观：MIUIX 界面使用 MiuixSnackbar；降级界面保留原生 Material 样式。
  static Widget snackbarBuilder(
      BuildContext context, MiuixSnackbarData data) {
    if (!PlatformCompatibility.instance.legacyUi) {
      return MiuixSnackbar(data: data);
    }
    final theme = Theme.of(context);
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(EchoUiSpec.spaceMd),
        child: Material(
          color: theme.colorScheme.inverseSurface,
          borderRadius: BorderRadius.circular(4),
          child: Padding(
            padding: const EdgeInsets.symmetric(
              horizontal: EchoUiSpec.spaceLg,
              vertical: EchoUiSpec.spaceMd,
            ),
            child: EchoText(
              data.visuals.message,
              color: theme.colorScheme.onInverseSurface,
            ),
          ),
        ),
      ),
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
        borderRadius: BorderRadius.circular(EchoUiSpec.cardCornerRadius),
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 420,
          maxHeight: size.height * 0.72,
        ),
        child: Padding(
          padding: const EdgeInsets.all(EchoUiSpec.spaceLg),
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
              const SizedBox(height: EchoUiSpec.spaceMd),
              Flexible(
                child: SingleChildScrollView(
                  child: EchoText(
                    message,
                    color: colors.onSurfaceVariantSummary,
                  ),
                ),
              ),
              const SizedBox(height: EchoUiSpec.spaceLg),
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
    );
  }
}
