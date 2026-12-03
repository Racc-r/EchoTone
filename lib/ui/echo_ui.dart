import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';

import '../network/share_message.dart';

/// HyperOS / MIUI 风格在 Flutter 层的统一规格。
///
/// 这里只复刻规范中 Compose 专属机制的 Flutter 对应实现：卡片层级与阴影、玻璃表面、
/// 气泡、动效曲线和列表稳定标识。模糊、描边、折射材质直接复用
/// `flutter_miuix` 已提供的 `MiuixGlass*` / `MiuixCard`，不重复实现着色器。
class EchoUiSpec {
  EchoUiSpec._();

  /// 分组卡片外边距：水平 12、底部 12，与规范的可读卡片间距一致。
  static const EdgeInsets cardMargin = EdgeInsets.fromLTRB(12, 0, 12, 12);

  /// 分组卡片内边距。
  static const EdgeInsets cardPadding = EdgeInsets.all(18);

  /// 页面标题到下方标签栏 / 卡片的间距。
  static const double sectionTitleGap = 16;

  /// 相邻分组卡片之间的间距。
  static const double cardGap = 16;

  /// 常规卡片圆角。
  static const double cardCornerRadius = 20;

  /// 气泡圆角。
  static const double bubbleCornerRadius = 16;
}

/// 透明度、颜色等效果类动画使用的 Flutter 曲线。
class EchoMotion {
  EchoMotion._();

  static const Duration standard = Duration(milliseconds: 180);
  static const Duration spatialDuration = Duration(milliseconds: 240);

  /// 透明度、颜色、遮罩等效果类动画。
  static const Curve effects = Curves.easeOutCubic;

  /// 尺寸、位置、缩放等空间类动画。
  static const Curve spatialCurve = Curves.easeInOutCubic;
}

/// Compose `HapticFeedbackType` 在 Flutter 中的对应触感入口。
class EchoHaptic {
  EchoHaptic._();

  static VoidCallback? tapGuard(VoidCallback? onPressed) {
    if (onPressed == null) return null;
    return () {
      HapticFeedback.selectionClick();
      onPressed();
    };
  }

  static void longPress() => HapticFeedback.mediumImpact();
}

/// 规范分组卡片： squircle 圆角、浅色主题阴影、深色主题关闭阴影。
class EchoCard extends StatelessWidget {
  const EchoCard({
    super.key,
    this.margin = EchoUiSpec.cardMargin,
    this.padding = EchoUiSpec.cardPadding,
    this.cornerRadius = EchoUiSpec.cardCornerRadius,
    this.onPressed,
    required this.child,
  });

  final EdgeInsetsGeometry margin;
  final EdgeInsetsGeometry padding;
  final double cornerRadius;
  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final brightness = Theme.of(context).brightness;
    final shadows = brightness == Brightness.light
        ? const [
            BoxShadow(
              color: Color.fromARGB(28, 0, 0, 0),
              blurRadius: 7,
              offset: Offset(0, 2),
            ),
          ]
        : <BoxShadow>[];

    return Container(
      margin: margin,
      decoration: BoxDecoration(boxShadow: shadows),
      child: MiuixCard(
        cornerRadius: cornerRadius,
        insideMargin: padding,
        onPressed: onPressed,
        child: child,
      ),
    );
  }
}

/// 玻璃操作表面：复用 `flutter_miuix` 的弹窗玻璃材质、描边与阴影。
///
/// 若需要背景采样，`MiuixLayerBackdropCapture` 必须与消费同一 backdrop 的玻璃组件
/// 互为兄弟节点；不能把玻璃组件包进捕获子树，避免递归采样。
class EchoGlassPanel extends StatelessWidget {
  const EchoGlassPanel({
    super.key,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    this.cornerRadius = EchoUiSpec.cardCornerRadius,
    required this.child,
  });

  final EdgeInsetsGeometry padding;
  final double cornerRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return MiuixGlassPanel(
      material: MiuixGlassMaterials.popupViewGlass(dark),
      stroke: MiuixGlassStrokes.small(dark),
      shadow: MiuixGlassShadows.regular,
      shape: MiuixGlassShape(cornerRadius: cornerRadius),
      shading: false,
      child: Padding(padding: padding, child: child),
    );
  }
}

/// 统一按钮：默认保留规范点按触感；需要时可为单个按钮关闭触感。
class EchoButton extends StatelessWidget {
  const EchoButton({
    super.key,
    this.onPressed,
    this.primary = false,
    this.colors,
    this.hapticFeedback = true,
    required this.child,
  });

  final VoidCallback? onPressed;
  final bool primary;
  final MiuixButtonColors? colors;
  final bool hapticFeedback;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MiuixButton(
      onPressed: hapticFeedback ? EchoHaptic.tapGuard(onPressed) : onPressed,
      colors: colors ??
          (primary ? MiuixButtonDefaults.buttonColorsPrimary(context) : null),
      child: child,
    );
  }
}

/// 聊天 / 文件气泡，按主题角色色、圆角和细描边绘制。
class EchoBubble extends StatelessWidget {
  const EchoBubble({
    super.key,
    required this.message,
    required this.sizeLabel,
    required this.maxBubbleWidth,
  });

  final ShareMessage message;
  final String sizeLabel;
  final double maxBubbleWidth;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final background = message.mine
        ? colors.primary
        : Color.alphaBlend(
            colors.onSurfaceVariantSummary.withOpacity(0.08),
            colors.surface,
          );
    final foreground = message.mine ? colors.onPrimary : colors.onSurface;

    return Align(
      alignment: message.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(maxWidth: maxBubbleWidth),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(EchoUiSpec.bubbleCornerRadius),
          border: Border.all(
            color: message.mine
                ? Colors.transparent
                : colors.onSurfaceVariantSummary.withOpacity(0.14),
          ),
        ),
        child: message.isFile
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  MiuixIcon(icon: Icons.insert_drive_file, tint: foreground),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        MiuixText(
                          message.fileName ?? '文件',
                          color: foreground,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        if (sizeLabel.isNotEmpty)
                          MiuixText(
                            sizeLabel,
                            color: foreground,
                            fontSize: 12,
                          ),
                        if (message.progress < 1)
                          MiuixText(
                            '传输中 ${(message.progress * 100).toStringAsFixed(0)}%',
                            color: foreground,
                            fontSize: 12,
                          ),
                      ],
                    ),
                  ),
                ],
              )
            : MiuixText(message.text ?? '', color: foreground),
      ),
    );
  }
}
