import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../core/platform_compatibility.dart';
import '../network/share_message.dart';
import 'echo_glass_ui_scope.dart';

/// EchoTone 共享设计系统：设计 token、动效/触感入口与统一外观组件。
///
/// 颜色一律取自 [MiuixTheme.of(context).colors] 的语义角色，不写死 RGB；
/// 明暗主题下都保持可读。模糊、描边、折射材质直接复用 `flutter_miuix`
/// 提供的 `MiuixGlass*` / `MiuixCard`，不在本文件重复实现着色器。
class EchoUiSpec {
  EchoUiSpec._();

  // ---------------------------------------------------------------------------
  // 间距 token：页面、卡片与列表统一复用，禁止各页面另起一套数值。
  // ---------------------------------------------------------------------------

  /// 卡片外边距：水平 12、底部 12，与规范的可读卡片间距一致。
  static const EdgeInsets cardMargin = EdgeInsets.fromLTRB(12, 0, 12, 12);

  /// 分组卡片内边距。
  static const EdgeInsets cardPadding = EdgeInsets.all(20);

  /// 页面标题到下方标签栏 / 卡片的间距。
  static const double sectionTitleGap = 16;

  /// 相邻分组卡片之间的间距。
  static const double cardGap = 16;

  /// 列表内相邻行之间的间距。
  static const double listRowGap = 12;

  /// 卡片内部标题行到描述次行的间距。
  static const double rowGap = 10;

  /// 紧凑间距（图标与文字、小标签之间）。
  static const double spaceXs = 4;
  static const double spaceSm = 8;
  static const double spaceMd = 12;
  static const double spaceLg = 16;
  static const double spaceXl = 20;

  // ---------------------------------------------------------------------------
  // 圆角 token。
  // ---------------------------------------------------------------------------

  /// 常规卡片圆角。
  static const double cardCornerRadius = 20;

  /// 气泡圆角。
  static const double bubbleCornerRadius = 18;

  /// 气泡尾部（贴边一侧）的小圆角。
  static const double bubbleTailRadius = 8;

  /// 控件 / 输入框圆角（对应规范 ControlCorner 16）。
  static const double controlCornerRadius = 16;

  /// 标签、徽章、小型容器圆角（对应规范按钮 / 芯片 15）。
  static const double chipCornerRadius = 15;

  /// 极小徽标圆角。
  static const double badgeCornerRadius = 10;

  // ---------------------------------------------------------------------------
  // 图标尺寸 token：导航、卡片前置、按钮与小图标保持同一套刻度。
  // ---------------------------------------------------------------------------

  /// 导航栏图标（底栏默认刻度 25；侧栏插槽由 FittedBox 等比容纳）。
  static const double iconSizeNav = 25;

  /// 卡片前置主图标。
  static const double iconSizeCard = 22;

  /// 按钮内图标。
  static const double iconSizeButton = 20;

  /// 辅助小图标。
  static const double iconSizeSmall = 18;

  /// 文件 / 设备前置图标容器边长。
  static const double leadingBoxSize = 46;

  // ---------------------------------------------------------------------------
  // 字号、字重与行高 token。
  // ---------------------------------------------------------------------------

  static const double fontSizeTitle = 18;
  static const double fontSizeBody = 15;
  static const double fontSizeCaption = 12;
  static const double fontSizeFootnote = 11;

  static const double lineHeightBody = 1.35;
  static const FontWeight fontWeightTitle = FontWeight.w600;
  static const FontWeight fontWeightBody = FontWeight.w400;

  /// 气泡内边距。
  static const EdgeInsets bubblePadding = EdgeInsets.symmetric(
    horizontal: 14,
    vertical: 11,
  );

  // ---------------------------------------------------------------------------
  // 触控与进度 token。
  // ---------------------------------------------------------------------------

  /// 最小触控目标边长（dp），与 `AdaptiveLayout.minTouchTarget` 对齐。
  static const double touchTargetMin = 48;

  /// 文件传输进度条最小高度。
  static const double progressBarMinHeight = 5;
}

/// 动效分组：透明度 / 颜色 / 遮罩等效果类动画，与尺寸 / 位置 / 缩放等
/// 空间类动画继续使用两组独立曲线。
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

  /// 点按触感：先轻量选择反馈，再执行原回调。
  static VoidCallback? tapGuard(VoidCallback? onPressed) {
    if (onPressed == null) return null;
    return () {
      HapticFeedback.selectionClick();
      onPressed();
    };
  }

  static void longPress() => HapticFeedback.mediumImpact();
}

/// 统一图标包装：全部使用 Material outline 线性字形，三态颜色由语义角色解析。
///
/// - [selected]：主色高亮；
/// - [disabled]：禁用弱化色；
/// - 其余为常规未选中态。
///
/// [size] 走 [EchoUiSpec] 刻度（导航 [EchoUiSpec.iconSizeNav]、卡片
/// [EchoUiSpec.iconSizeCard]、按钮 [EchoUiSpec.iconSizeButton]、辅助
/// [EchoUiSpec.iconSizeSmall]）；[label] 为空时图标为装饰性，不挂语义标签。
class EchoIcon extends StatelessWidget {
  const EchoIcon({
    super.key,
    required this.icon,
    this.size,
    this.selected = false,
    this.disabled = false,
    this.label,
  });

  final IconData icon;
  final double? size;
  final bool selected;
  final bool disabled;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final Color tint;
    if (disabled) {
      tint = colors.disabledOnSurface;
    } else if (selected) {
      tint = colors.primary;
    } else {
      tint = colors.onSurfaceVariantSummary;
    }
    return MiuixIcon(
      icon: icon,
      tint: tint,
      size: size ?? EchoUiSpec.iconSizeCard,
      contentDescription: label,
    );
  }
}

/// 应用内统一文本：强制关闭文本装饰，避免 Miuix / Material 默认样式在二级页面残留下划线。
class EchoText extends StatelessWidget {
  const EchoText(
    this.text, {
    super.key,
    this.color,
    this.fontSize,
    this.fontWeight,
    this.fontFamily,
    this.letterSpacing,
    this.fontStyle,
    this.textAlign,
    this.height,
    this.maxLines,
    this.overflow,
    this.softWrap = true,
    this.style,
  });

  final String text;
  final Color? color;
  final double? fontSize;
  final FontWeight? fontWeight;
  final String? fontFamily;
  final double? letterSpacing;
  final FontStyle? fontStyle;
  final TextAlign? textAlign;
  final double? height;
  final int? maxLines;
  final TextOverflow? overflow;
  final bool softWrap;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    return MiuixText(
      text,
      color: color ??
          (EchoGlassUiScope.of(context)
              ? MiuixTheme.of(context).colors.onSurface
              : null),
      fontSize: fontSize,
      fontWeight: fontWeight,
      fontFamily: fontFamily,
      letterSpacing: letterSpacing,
      fontStyle: fontStyle,
      decoration: TextDecoration.none,
      textAlign: textAlign,
      height: height,
      maxLines: maxLines,
      overflow: overflow,
      softWrap: softWrap,
      style: style,
    );
  }
}

/// 规范分组卡片：squircle 圆角、浅色主题柔和阴影、深色主题关闭阴影。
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
    if (EchoGlassUiScope.of(context)) {
      final content = onPressed == null
          ? child
          : GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: EchoHaptic.tapGuard(onPressed),
              child: child,
            );
      return GlassContainer.card(
        margin: margin,
        padding: padding,
        quality: GlassQuality.standard,
        shape: LiquidRoundedSuperellipse(borderRadius: cornerRadius),
        child: content,
      );
    }

    final theme = MiuixTheme.of(context);
    final light = theme.brightness == Brightness.light;
    final shadows = light
        ? <BoxShadow>[
            BoxShadow(
              color: theme.colors.onSurface.withValues(alpha: 0.11),
              blurRadius: 7,
              offset: const Offset(0, 2),
            ),
          ]
        : const <BoxShadow>[];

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

/// 统一输入框：普通界面沿用 Miuix，玻璃界面使用 Liquid Glass 输入表面。
class EchoTextField extends StatelessWidget {
  const EchoTextField({
    super.key,
    required this.controller,
    required this.label,
    this.icon,
    this.keyboardType,
    this.obscureText = false,
    this.singleLine = false,
    this.maxLines,
    this.onSubmitted,
  });

  final TextEditingController controller;
  final String label;
  final IconData? icon;
  final TextInputType? keyboardType;
  final bool obscureText;
  final bool singleLine;
  final int? maxLines;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) {
    if (!EchoGlassUiScope.of(context)) {
      return MiuixTextField(
        controller: controller,
        keyboardType: keyboardType,
        label: label,
        leadingIcon: icon == null
            ? null
            : Padding(
                padding: const EdgeInsets.only(left: 12, right: 10),
                child: EchoIcon(icon: icon!),
              ),
        singleLine: singleLine,
        obscureText: obscureText,
        onSubmitted: onSubmitted,
      );
    }

    final colors = MiuixTheme.of(context).colors;
    return GlassTextField(
      controller: controller,
      keyboardType: keyboardType,
      obscureText: obscureText,
      onSubmitted: onSubmitted,
      placeholder: label,
      prefixIcon: icon == null
          ? null
          : EchoIcon(
              icon: icon!,
              size: EchoUiSpec.iconSizeCard,
            ),
      maxLines: singleLine ? 1 : (maxLines ?? 3),
      minHeight: 52,
      shape: const LiquidRoundedRectangle(
        borderRadius: EchoUiSpec.controlCornerRadius,
      ),
      quality: GlassQuality.standard,
      textStyle: TextStyle(
        fontFamily: 'MiSans',
        fontSize: EchoUiSpec.fontSizeBody,
        color: colors.onSurface,
        decoration: TextDecoration.none,
      ),
      placeholderStyle: TextStyle(
        fontFamily: 'MiSans',
        fontSize: EchoUiSpec.fontSizeBody,
        color: colors.onSurfaceVariantSummary,
        decoration: TextDecoration.none,
      ),
    );
  }
}

/// 玻璃操作表面：复用 `flutter_miuix` 的弹窗玻璃材质、描边与阴影。
///
/// 若需要背景采样，`MiuixLayerBackdropCapture` 必须与消费同一 backdrop 的
/// 玻璃组件互为兄弟节点；不能把玻璃组件包进捕获子树，避免递归采样。
class EchoGlassPanel extends StatelessWidget {
  const EchoGlassPanel({
    super.key,
    this.padding = const EdgeInsets.symmetric(
      horizontal: EchoUiSpec.spaceMd,
      vertical: EchoUiSpec.spaceSm,
    ),
    this.cornerRadius = EchoUiSpec.cardCornerRadius,
    required this.child,
  });

  final EdgeInsetsGeometry padding;
  final double cornerRadius;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = MiuixTheme.of(context);
    if (PlatformCompatibility.instance.legacyUi) {
      return Container(
        decoration: ShapeDecoration(
          color: theme.colors.surfaceContainerHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(cornerRadius),
          ),
        ),
        child: Padding(padding: padding, child: child),
      );
    }

    final dark = theme.brightness == Brightness.dark;
    return MiuixGlassPanel(
      // 未接入 backdrop 捕获时，面板由组件内部降级为实色；填充取语义
      // surfaceContainerHigh，避免沿用包内置的硬编码白 / 深灰底。若后续接入
      // backdrop，捕获层必须与本面板互为兄弟节点，不得包进同一采样子树。
      fill: theme.colors.surfaceContainerHigh,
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
    final effective =
        hapticFeedback ? EchoHaptic.tapGuard(onPressed) : onPressed;
    if (EchoGlassUiScope.of(context)) {
      final theme = MiuixTheme.of(context);
      return GlassButton.custom(
        onTap: effective ?? () {},
        enabled: onPressed != null,
        height: EchoUiSpec.touchTargetMin,
        style: GlassButtonStyle.filled,
        tintColor: primary ? theme.colors.primary : null,
        shape: const LiquidRoundedRectangle(
          borderRadius: EchoUiSpec.controlCornerRadius,
        ),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: EchoUiSpec.spaceLg,
          ),
          child: child,
        ),
      );
    }
    return MiuixButton(
      onPressed: effective,
      colors: colors ??
          (primary ? MiuixButtonDefaults.buttonColorsPrimary(context) : null),
      minHeight: EchoUiSpec.touchTargetMin,
      child: child,
    );
  }
}

/// 卡片标题行：前置图标容器 + 主标题 + 可选描述次行 + 可选尾部组件。
///
/// 所有卡片头部统一走该组件，保证图标刻度、左对齐基线与标题/描述层级一致。
class EchoCardHeader extends StatelessWidget {
  const EchoCardHeader({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final glass = EchoGlassUiScope.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: EchoUiSpec.leadingBoxSize,
          height: EchoUiSpec.leadingBoxSize,
          decoration: BoxDecoration(
            color: glass
                ? colors.onSurface.withValues(alpha: 0.08)
                : colors.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(EchoUiSpec.chipCornerRadius),
          ),
          child: EchoIcon(
            icon: icon,
            size: EchoUiSpec.iconSizeCard,
            selected: true,
          ),
        ),
        const SizedBox(width: EchoUiSpec.spaceMd),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              EchoText(
                title,
                fontSize: EchoUiSpec.fontSizeBody,
                fontWeight: EchoUiSpec.fontWeightTitle,
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                const SizedBox(height: EchoUiSpec.spaceXs),
                EchoText(
                  subtitle!,
                  color: colors.onSurfaceVariantSummary,
                  fontSize: EchoUiSpec.fontSizeCaption,
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[
          const SizedBox(width: EchoUiSpec.spaceMd),
          trailing!,
        ],
      ],
    );
  }
}

/// 空态占位：居中图标徽章 + 标题 + 辅助说明，供设备列表与消息会话复用。
class EchoEmptyState extends StatelessWidget {
  const EchoEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
  });

  final IconData icon;
  final String title;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final glass = EchoGlassUiScope.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: EchoUiSpec.spaceXl,
          vertical: EchoUiSpec.spaceXl,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: EchoUiSpec.leadingBoxSize + EchoUiSpec.spaceSm,
              height: EchoUiSpec.leadingBoxSize + EchoUiSpec.spaceSm,
              decoration: BoxDecoration(
                color: glass
                    ? colors.onSurface.withValues(alpha: 0.08)
                    : colors.surfaceContainerHigh,
                borderRadius:
                    BorderRadius.circular(EchoUiSpec.cardCornerRadius),
              ),
              child: EchoIcon(
                icon: icon,
                size: EchoUiSpec.iconSizeCard,
              ),
            ),
            const SizedBox(height: EchoUiSpec.spaceLg),
            EchoText(
              title,
              fontSize: EchoUiSpec.fontSizeBody,
              fontWeight: EchoUiSpec.fontWeightTitle,
            ),
            if (subtitle != null && subtitle!.isNotEmpty) ...[
              const SizedBox(height: EchoUiSpec.spaceSm),
              EchoText(
                subtitle!,
                color: colors.onSurfaceVariantSummary,
                fontSize: EchoUiSpec.fontSizeCaption,
                textAlign: TextAlign.center,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String _formatBubbleTime(DateTime time) {
  final hour = time.hour.toString().padLeft(2, '0');
  final minute = time.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

/// 聊天 / 文件气泡：发出与接收分色，贴边一侧使用小尾部圆角。
class EchoBubble extends StatelessWidget {
  const EchoBubble({
    super.key,
    required this.message,
    required this.sizeLabel,
    required this.maxBubbleWidth,
    this.showTime = true,
  });

  final ShareMessage message;
  final String sizeLabel;
  final double maxBubbleWidth;
  final bool showTime;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final background =
        message.mine ? colors.primary : colors.surfaceContainerHigh;
    final foreground = message.mine ? colors.onPrimary : colors.onSurface;
    final metaForeground = message.mine
        ? colors.onPrimary.withValues(alpha: 0.82)
        : colors.onSurfaceVariantSummary;
    final borderColor = message.mine
        ? Colors.transparent
        : colors.outline.withValues(alpha: 0.14);

    final radius = message.mine
        ? const BorderRadius.only(
            topLeft: Radius.circular(EchoUiSpec.bubbleCornerRadius),
            topRight: Radius.circular(EchoUiSpec.bubbleCornerRadius),
            bottomLeft: Radius.circular(EchoUiSpec.bubbleCornerRadius),
            bottomRight: Radius.circular(EchoUiSpec.bubbleTailRadius),
          )
        : const BorderRadius.only(
            topLeft: Radius.circular(EchoUiSpec.bubbleCornerRadius),
            topRight: Radius.circular(EchoUiSpec.bubbleCornerRadius),
            bottomRight: Radius.circular(EchoUiSpec.bubbleCornerRadius),
            bottomLeft: Radius.circular(EchoUiSpec.bubbleTailRadius),
          );

    return Align(
      alignment: message.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment:
            message.mine ? CrossAxisAlignment.end : CrossAxisAlignment.start,
        children: [
          Container(
            constraints: BoxConstraints(maxWidth: maxBubbleWidth),
            padding: EchoUiSpec.bubblePadding,
            decoration: BoxDecoration(
              color: background,
              borderRadius: radius,
              border: Border.all(color: borderColor),
            ),
            child: message.isFile
                ? _FileContent(
                    message: message,
                    sizeLabel: sizeLabel,
                    foreground: foreground,
                    metaForeground: metaForeground,
                  )
                : EchoText(
                    message.text ?? '',
                    color: foreground,
                    height: EchoUiSpec.lineHeightBody,
                  ),
          ),
          if (showTime) ...[
            const SizedBox(height: EchoUiSpec.spaceXs),
            EchoText(
              _formatBubbleTime(message.time),
              color: colors.onSurfaceVariantSummary,
              fontSize: EchoUiSpec.fontSizeFootnote,
            ),
          ],
        ],
      ),
    );
  }
}

class _FileContent extends StatelessWidget {
  const _FileContent({
    required this.message,
    required this.sizeLabel,
    required this.foreground,
    required this.metaForeground,
  });

  final ShareMessage message;
  final String sizeLabel;
  final Color foreground;
  final Color metaForeground;

  @override
  Widget build(BuildContext context) {
    final transferring = message.progress < 1;
    final percent = (message.progress * 100).toStringAsFixed(0);
    final metaParts = <String>[
      if (sizeLabel.isNotEmpty) sizeLabel,
      if (transferring) '传输中 $percent%',
    ];

    return Stack(
      clipBehavior: Clip.none,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: EchoUiSpec.leadingBoxSize * 0.84,
              height: EchoUiSpec.leadingBoxSize * 0.84,
              decoration: BoxDecoration(
                color: foreground.withValues(alpha: 0.12),
                borderRadius:
                    BorderRadius.circular(EchoUiSpec.chipCornerRadius),
              ),
              child: MiuixIcon(
                icon: Icons.insert_drive_file_outlined,
                tint: foreground,
                size: EchoUiSpec.iconSizeButton,
              ),
            ),
            const SizedBox(width: EchoUiSpec.spaceMd),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  EchoText(
                    message.fileName ?? '文件',
                    color: foreground,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    fontSize: EchoUiSpec.fontSizeBody,
                  ),
                  if (metaParts.isNotEmpty) ...[
                    const SizedBox(height: EchoUiSpec.spaceXs),
                    EchoText(
                      metaParts.join(' · '),
                      color: metaForeground,
                      fontSize: EchoUiSpec.fontSizeCaption,
                    ),
                  ],
                  if (transferring) ...[
                    const SizedBox(height: EchoUiSpec.spaceSm),
                    ClipRRect(
                      borderRadius:
                          BorderRadius.circular(EchoUiSpec.badgeCornerRadius),
                      child: LinearProgressIndicator(
                        value: message.progress.clamp(0, 1),
                        minHeight: EchoUiSpec.progressBarMinHeight,
                        color: foreground,
                        backgroundColor: foreground.withValues(alpha: 0.2),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
        if (message.blocked)
          Positioned(
            left: -4,
            top: -4,
            child: GestureDetector(
              onTap: () => showDialog<void>(
                context: context,
                builder: (context) => AlertDialog(
                  title: const EchoText('文件违规'),
                  content: EchoText(
                    message.violationReason ?? '该文件违规，无法发送。',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(context).maybePop(),
                      child: const EchoText('知道了'),
                    ),
                  ],
                ),
              ),
              child: Container(
                width: 20,
                height: 20,
                decoration: const BoxDecoration(
                  color: Color(0xFFD93025),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.error_outline,
                  color: Colors.white,
                  size: 14,
                ),
              ),
            ),
          ),
      ],
    );
  }
}
