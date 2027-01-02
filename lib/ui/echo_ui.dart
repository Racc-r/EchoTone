import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';

import '../core/platform_compatibility.dart';
import '../network/share_message.dart';
import 'echo_symbol_icons.dart';

/// 绑定 / 换绑不可更改提示文案；确认弹窗正文与注册确认框共用本句，
/// 避免两处文案漂移。
const String echoBindImmutableNotice = '手机号/邮箱绑定后暂不支持换绑，请注意绑定手机号/邮箱是否正确。';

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

  /// 卡片外边距：左右边距保持现状，纵向间距统一交给 [cardGap]。
  static const EdgeInsets cardMargin = EdgeInsets.fromLTRB(8, 0, 8, 0);

  /// 分组卡片内边距。
  static const EdgeInsets cardPadding = EdgeInsets.all(18);

  /// 页面标题到下方标签栏 / 卡片的间距。
  static const double sectionTitleGap = 12;

  /// 首页滚动内容额外底部余量：内容不足一屏时也能上滑折叠顶栏大标题。
  static const double topBarCollapseScrollAllowance = 64;

  /// 相邻分组卡片之间的基础间距；参考系统设置分组卡片的紧凑留白。
  static const double cardGap = 10;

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
  static const double iconSizeCard = 20;

  /// 按钮内图标。
  static const double iconSizeButton = 18;

  /// 辅助小图标。
  static const double iconSizeSmall = 16;

  /// 文件 / 设备前置图标容器边长。
  static const double leadingBoxSize = 44;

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

  /// 弹窗进入时长：与 Miuix `dialogEnter` 弹簧节奏对齐的固定时长。
  static const Duration dialogEnterDuration = Duration(milliseconds: 240);

  /// 弹窗退出时长：略短于进入，退出不拖尾。
  static const Duration dialogExitDuration = Duration(milliseconds: 180);

  /// 透明度、颜色、遮罩等效果类动画。
  static const Curve effects = Curves.easeOutCubic;

  /// 尺寸、位置、缩放等空间类动画。
  static const Curve spatialCurve = Curves.easeInOutCubic;

  /// 弹窗进场缓出曲线（Miuix `standardDecelerate` 同源的柔和回弹节奏）。
  static const Curve dialogEnterCurve = Curves.easeOutCubic;

  /// 弹窗退场缓入曲线。
  static const Curve dialogExitCurve = Curves.easeInCubic;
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

/// 顶栏标题强制使用固定字号，不随系统字体缩放变化。
///
/// 只包住顶部 AppBar，不影响正文和其他控件跟随系统字体；
/// 大标题 32 -> 28，小标题 20 -> 18。
class EchoTopBarTypography extends StatelessWidget {
  const EchoTopBarTypography({super.key, required this.child});

  static const double largeTitleSize = 28;
  static const double smallTitleSize = 18;

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = MiuixTheme.of(context);
    final textStyles = theme.textStyles.copy(
      title1: theme.textStyles.title1.copyWith(fontSize: largeTitleSize),
      title3: theme.textStyles.title3.copyWith(fontSize: smallTitleSize),
    );
    final fixedTheme = MiuixThemeData(
      colors: theme.colors,
      textStyles: textStyles,
      brightness: theme.brightness,
      fontWeightAdjustment: theme.fontWeightAdjustment,
    );
    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
      child: MiuixTheme(data: fixedTheme, child: child),
    );
  }
}

/// 固定字号的小顶栏，转发 [MiuixSmallTopAppBar] 的参数。
class EchoSmallTopAppBar extends StatelessWidget {
  const EchoSmallTopAppBar({
    super.key,
    required this.title,
    this.color,
    this.titleColor,
    this.subtitle = '',
    this.subtitleColor,
    this.navigationIcon,
    this.actions,
    this.scrollBehavior,
    this.defaultWindowInsetsPadding = true,
    this.titlePadding = MiuixTopAppBarDefaults.titlePadding,
    this.navigationIconPadding = MiuixTopAppBarDefaults.navigationIconPadding,
    this.actionIconPadding = MiuixTopAppBarDefaults.actionIconPadding,
    this.bottomContent,
  });

  final String title;
  final Color? color;
  final Color? titleColor;
  final String subtitle;
  final Color? subtitleColor;
  final Widget? navigationIcon;
  final List<Widget>? actions;
  final MiuixScrollBehavior? scrollBehavior;
  final bool defaultWindowInsetsPadding;
  final double titlePadding;
  final double navigationIconPadding;
  final double actionIconPadding;
  final Widget? bottomContent;

  @override
  Widget build(BuildContext context) {
    return EchoTopBarTypography(
      child: MiuixSmallTopAppBar(
        title: title,
        color: color,
        titleColor: titleColor,
        subtitle: subtitle,
        subtitleColor: subtitleColor,
        navigationIcon: navigationIcon,
        actions: actions,
        scrollBehavior: scrollBehavior,
        defaultWindowInsetsPadding: defaultWindowInsetsPadding,
        titlePadding: titlePadding,
        navigationIconPadding: navigationIconPadding,
        actionIconPadding: actionIconPadding,
        bottomContent: bottomContent,
      ),
    );
  }
}

/// 统一图标包装：默认 Material 线性字形，常见功能图标映射为第二版 HyperOS 4
/// 实心蓝色图标；三态颜色仍由语义角色解析。
///
/// - [selected]：主色高亮；
/// - [disabled]：禁用弱化色；
/// - 其余为常规未选中态。
///
/// [size] 走 [EchoUiSpec] 刻度（导航 [EchoUiSpec.iconSizeNav]、卡片
/// [EchoUiSpec.iconSizeCard]、按钮 [EchoUiSpec.iconSizeButton]、辅助
/// [EchoUiSpec.iconSizeSmall]）；[label] 为空时图标为装饰性，不挂语义标签。
/// 设备列表卡片前置图标：Windows 设备显示电脑，其余显示手机。
IconData echoDeviceIcon({required bool isWindows}) =>
    isWindows ? Icons.computer : Icons.phone_iphone;

class EchoIcon extends StatelessWidget {
  const EchoIcon({
    super.key,
    required this.icon,
    this.vectorOverride,
    this.size,
    this.selected = false,
    this.disabled = false,
    this.label,
  });

  final IconData icon;
  /// 指定时优先使用该矢量图标，不再按 Material 图标名查第二版映射。
  final MiuixVectorIcon? vectorOverride;
  final double? size;
  final bool selected;
  final bool disabled;
  final String? label;

  /// 第二版 HyperOS 4 图标：仍保留原 Material 图标参数，渲染时替换为 OS4 矢量图标。
  /// 例外：验证码输入框的 dialpad_outlined 必须保持原版图标。
  static final Map<IconData, MiuixVectorIcon> _os4Overrides = {
    Icons.touch_app_outlined: MiuixIcons.os4.screenMirroring,
    Icons.screen_share_outlined: MiuixIcons.os4.share,
    Icons.person_outline: MiuixIcons.os4.contactsCircle,
    Icons.wifi_outlined: MiuixIcons.os4.link,
    Icons.stop_circle_outlined: MiuixIcons.os4.close,
    Icons.wifi_tethering_outlined: MiuixIcons.os4.screenMirroring,
    Icons.devices_outlined: MiuixIcons.os4.layers,
    Icons.chat_bubble_outline: MiuixIcons.os4.messages,
    Icons.attach_file_outlined: MiuixIcons.os4.file,
    Icons.send_outlined: MiuixIcons.os4.send,
    Icons.security_outlined: MiuixIcons.os4.lock,
    Icons.settings_outlined: MiuixIcons.os4.settings,
    Icons.settings_accessibility_outlined: MiuixIcons.os4.settings,
    Icons.qr_code_2_outlined: MiuixIcons.os4.scan,
    Icons.manage_accounts_outlined: MiuixIcons.os4.contactsCircle,
    Icons.login_outlined: MiuixIcons.os4.import,
    Icons.local_dining_outlined: MiuixIcons.os4.gift,
    Icons.verified_outlined: MiuixIcons.os4.ok,
    Icons.feedback_outlined: MiuixIcons.os4.report,
    Icons.forum_outlined: MiuixIcons.os4.messages,
    Icons.download_for_offline_outlined: MiuixIcons.os4.download,
    Icons.password_outlined: MiuixIcons.os4.lock,
    Icons.cloud_off_outlined: MiuixIcons.os4.cloudFill,
    Icons.system_update_outlined: MiuixIcons.os4.update,
    Icons.smartphone_outlined: MiuixIcons.os4.screenCapture,
    Icons.favorite_border: MiuixIcons.os4.favorites,
    Icons.campaign_outlined: MiuixIcons.os4.notifications,
    Icons.lock_outline: MiuixIcons.os4.lock,
    Icons.alternate_email_outlined: MiuixIcons.os4.email,
    Icons.sms_outlined: MiuixIcons.os4.messages,
    Icons.check_outlined: MiuixIcons.os4.ok,
    Icons.badge_outlined: MiuixIcons.os4.contactsCircle,
    Icons.group_outlined: MiuixIcons.os4.community,
    Icons.account_circle_outlined: MiuixIcons.os4.contactsCircle,
    Icons.person_add_outlined: MiuixIcons.os4.addCircle,
    Icons.link_outlined: MiuixIcons.os4.link,
    Icons.notes_outlined: MiuixIcons.os4.notes,
    Icons.phone_outlined: MiuixIcons.os4.phone,
    Icons.logout_outlined: MiuixIcons.os4.back,
    Icons.gavel_outlined: MiuixIcons.os4.report,
    Icons.block_outlined: MiuixIcons.os4.blocklist,
    Icons.chevron_right_outlined: MiuixIcons.os4.chevronForward,
    Icons.chevron_left: MiuixIcons.os4.chevronBackward,
    Icons.check_circle_outline: MiuixIcons.os4.ok,
    Icons.cloud_outlined: MiuixIcons.os4.cloudFill,
    Icons.history_outlined: MiuixIcons.os4.recent,
    Icons.visibility_outlined: MiuixIcons.os4.show,
    Icons.visibility_off_outlined: MiuixIcons.os4.hide,
    Icons.link_off_outlined: MiuixIcons.os4.remove,
    Icons.insert_drive_file_outlined: MiuixIcons.os4.file,
    Icons.error_outline_rounded: MiuixIcons.os4.report,
    Icons.warning_amber_outlined: MiuixIcons.os4.report,
    Icons.error_outline: MiuixIcons.os4.report,
    Icons.cast_connected_outlined: MiuixIcons.os4.screenCapture,
    Icons.cast_outlined: MiuixIcons.os4.screenMirroring,
    Icons.videocam_off_outlined: MiuixIcons.os4.hide,
    Icons.videocam_outlined: MiuixIcons.os4.recording,
  };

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
    final vector = vectorOverride ?? _os4Overrides[icon];
    return MiuixIcon(
      icon: vector == null ? icon : null,
      vector: vector,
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
      color: color,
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
    return Padding(
      padding: margin,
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
    this.compact = false,
    this.colors,
    this.hapticFeedback = true,
    required this.child,
  });

  final VoidCallback? onPressed;
  final bool primary;
  final bool compact;
  final MiuixButtonColors? colors;
  final bool hapticFeedback;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return MiuixButton(
      onPressed: hapticFeedback ? EchoHaptic.tapGuard(onPressed) : onPressed,
      colors: colors ??
          (primary ? MiuixButtonDefaults.buttonColorsPrimary(context) : null),
      minWidth: compact ? 0 : MiuixButtonDefaults.minWidth,
      minHeight: compact ? 26 : EchoUiSpec.touchTargetMin,
      insideMargin: compact
          ? const EdgeInsets.symmetric(horizontal: 10, vertical: 3)
          : MiuixButtonDefaults.insideMargin,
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
    this.vectorOverride,
    required this.title,
    this.subtitle,
    this.trailing,
    this.largeTitle = false,
    this.titleHeight,
    this.subtitleGap,
  });

  final IconData icon;
  /// 指定时优先使用该矢量图标，不再使用卡片标题的 Symbol 映射。
  final MiuixVectorIcon? vectorOverride;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool largeTitle;
  final double? titleHeight;
  final double? subtitleGap;

  /// 卡片主图标与 Compose 预览保持一致：使用 Miuix Symbol 的精确字形。
  static final Map<IconData, MiuixVectorIcon> _symbolIcons = {
    Icons.wifi_outlined: EchoSymbolIcons.link,
    Icons.security_outlined: EchoSymbolIcons.lock,
    Icons.screen_share_outlined: EchoSymbolIcons.screenCapture,
    Icons.smartphone_outlined: EchoSymbolIcons.screenMirroring,
    Icons.person_outline: EchoSymbolIcons.contactsCircle,
    Icons.settings_outlined: EchoSymbolIcons.settings,
    Icons.favorite_border: EchoSymbolIcons.favorites,
    Icons.feedback_outlined: EchoSymbolIcons.report,
    Icons.campaign_outlined: EchoSymbolIcons.info,
    Icons.system_update_outlined: EchoSymbolIcons.update,
    Icons.badge_outlined: EchoSymbolIcons.contactsCircle,
    Icons.manage_accounts_outlined: EchoSymbolIcons.contactsCircle,
    Icons.gavel_outlined: EchoSymbolIcons.report,
    Icons.history_outlined: EchoSymbolIcons.browsingHistory,
    Icons.group_outlined: EchoSymbolIcons.community,
    Icons.link_outlined: EchoSymbolIcons.link,
  };

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final symbol = vectorOverride ?? _symbolIcons[icon];
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: EchoUiSpec.leadingBoxSize,
          height: EchoUiSpec.leadingBoxSize,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: colors.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(EchoUiSpec.chipCornerRadius),
          ),
          child: EchoIcon(
            icon: icon,
            vectorOverride: symbol,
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
                fontSize: largeTitle
                    ? EchoUiSpec.fontSizeTitle
                    : EchoUiSpec.fontSizeBody,
                fontWeight: EchoUiSpec.fontWeightTitle,
                height: titleHeight,
              ),
              if (subtitle != null && subtitle!.isNotEmpty) ...[
                SizedBox(height: subtitleGap ?? EchoUiSpec.spaceXs),
                EchoText(
                  subtitle!,
                  color: colors.onSurfaceVariantSummary,
                  fontSize: EchoUiSpec.fontSizeFootnote,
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
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: colors.surfaceContainerHigh,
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
    this.onFileTap,
  });

  final ShareMessage message;
  final String sizeLabel;
  final double maxBubbleWidth;
  final bool showTime;
  final VoidCallback? onFileTap;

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
                    onTap: onFileTap,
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
    this.onTap,
  });

  final ShareMessage message;
  final String sizeLabel;
  final Color foreground;
  final Color metaForeground;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final transferring = message.progress < 1;
    final canDownload = !transferring &&
        !message.blocked &&
        message.localPath != null &&
        message.localPath!.isNotEmpty;
    final percent = (message.progress * 100).toStringAsFixed(0);
    final metaParts = <String>[
      if (sizeLabel.isNotEmpty) sizeLabel,
      if (transferring) '传输中 $percent%',
    ];

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: canDownload ? onTap : null,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: EchoUiSpec.leadingBoxSize * 0.84,
                height: EchoUiSpec.leadingBoxSize * 0.84,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: foreground.withValues(alpha: 0.12),
                  borderRadius:
                      BorderRadius.circular(EchoUiSpec.chipCornerRadius),
                ),
                child: MiuixIcon(
                  vector: MiuixIcons.os4.file,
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
              if (canDownload) ...[
                const SizedBox(width: EchoUiSpec.spaceSm),
                MiuixIcon(
                  vector: MiuixIcons.os4.download,
                  size: EchoUiSpec.iconSizeButton,
                  tint: metaForeground,
                ),
              ],
            ],
          ),
          if (message.blocked)
            Positioned(
              left: -4,
              top: -4,
              child: GestureDetector(
                onTap: () => showEchoAlertDialog(
                  context,
                  title: '文件违规',
                  message: message.violationReason ?? '该文件违规，无法发送。',
                  actionText: '知道了',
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
      ),
    );
  }
}

/// MIUIX 风格双按钮确认弹窗；返回 `true` 表示确认，`false` / null 表示取消。
Future<bool?> showEchoConfirmDialog(
  BuildContext context, {
  required String title,
  required String message,
  String confirmText = '确定',
  String cancelText = '取消',
  IconData icon = Icons.info_outline,
  double? confirmButtonWidth,
}) {
  return showDialog<bool>(
    context: context,
    barrierDismissible: false,
    animationStyle: PlatformCompatibility.instance.legacyUi
        ? null
        : AnimationStyle.noAnimation,
    routeSettings: RouteSettings(name: 'EchoConfirmDialog', arguments: title),
    builder: (context) => EchoConfirmDialog(
      icon: icon,
      title: title,
      message: message,
      confirmText: confirmText,
      cancelText: cancelText,
      confirmButtonWidth: confirmButtonWidth,
    ),
  );
}

/// 局域网权限说明正文：旧配对卡副标题中的权限说明移到这里。
const String lanPermissionExplanationMessage =
    '局域网连接\n需获取网络及定位权限才可使用：网络与定位均用于发现同一 Wi-Fi 或近距离配对设备。';

/// 使用中检测到缺少局域网权限时，先展示说明弹窗，再进入系统授权。
Future<bool> showLanPermissionExplanationDialog(BuildContext context) async {
  return await showEchoConfirmDialog(
        context,
        title: '局域网权限说明',
        message: lanPermissionExplanationMessage,
        confirmText: '开始授权',
        cancelText: '取消',
      ) ??
      false;
}

/// MIUIX 风格单按钮提示弹窗。
Future<T?> showEchoAlertDialog<T>(
  BuildContext context, {
  required String title,
  required String message,
  String actionText = '知道了',
  IconData icon = Icons.info_outline,
  bool barrierDismissible = true,
  T? result,
}) {
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    animationStyle: PlatformCompatibility.instance.legacyUi
        ? null
        : AnimationStyle.noAnimation,
    routeSettings: RouteSettings(name: 'EchoAlertDialog', arguments: title),
    builder: (context) => EchoAlertDialog<T>(
      icon: icon,
      title: title,
      message: message,
      actionText: actionText,
      result: result,
    ),
  );
}

/// 弹窗共享视觉规范：圆角、内边距、间距、最大尺寸与按钮排布统一取自本类，
/// 选择类确认弹窗、单按钮提示弹窗与更新公告弹窗共用同一套比例。
///
/// 数值以原更新公告弹窗为准：maxWidth 420、圆角 20、内边距 16；
/// 长文本通过 [Flexible] + [SingleChildScrollView] 获得最大高度限制。
class EchoDialogSpec {
  EchoDialogSpec._();

  /// 卡片最大宽度（Miuix `MiuixDialogDefaults.maxWidth = 420`）。
  static const double maxWidth = 420;

  /// 卡片圆角：与原更新公告弹窗一致。
  static const double cornerRadius = EchoUiSpec.cardCornerRadius;

  /// 卡片内边距：与原更新公告弹窗一致。
  static const EdgeInsets insideMargin = EdgeInsets.all(EchoUiSpec.spaceLg);

  /// 内容较短时允许的最大高度占视口比例，超出后正文滚动。
  static const double maxHeightRatio = 0.72;

  /// 弹窗标题字号：比页面主标题收敛一档，避免小屏弹窗显得拥挤。
  static const double titleFontSize = 16;

  /// 弹窗正文字号：长公告与确认文案统一使用更紧凑的阅读字号。
  static const double messageFontSize = 14;

  /// 弹窗操作按钮字号，与登录、查看公告等主按钮使用同一文字规格。
  static const double actionFontSize = 17;

  /// 弹窗操作按钮字重。
  static const FontWeight actionFontWeight = FontWeight.w400;

  /// 双按钮场景下的最小触控宽度；实际宽度随文案和内边距自适应，避免长文案被裁切。
  static const double compactActionWidth = 88;

  /// 双按钮场景下的紧凑方块高度。
  static const double compactActionHeight = 48;

  /// 标题与正文之间的间距。
  static const double titleMessageGap = 12;

  /// 正文与按钮行之间的间距：与原更新公告弹窗一致。
  static const double messageActionsGap = EchoUiSpec.spaceLg;

  /// 按钮之间的横向间距。
  static const double actionGap = 8;

  /// 双按钮行在卡片内的对齐方式（右对齐，与 Miuix 确认弹窗一致）。
  static const MainAxisAlignment actionsAlignment = MainAxisAlignment.end;
}

/// 弹窗进场动画：整张卡片与标题、正文、按钮同步淡入并轻微放大，
/// 避免只动卡片背景或让文字单独滞后出现。
class EchoDialogTransition extends StatefulWidget {
  const EchoDialogTransition({super.key, required this.child});

  final Widget child;

  @override
  State<EchoDialogTransition> createState() => _EchoDialogTransitionState();
}

class _EchoDialogTransitionState extends State<EchoDialogTransition>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _opacity;
  late final Animation<double> _scale;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _opacity = CurvedAnimation(
      parent: _controller,
      curve: Curves.easeOutCubic,
    );
    // 卡片、标题、正文和按钮都在同一个过渡内，使用同一套轻微回弹弹出曲线。
    _scale = Tween<double>(begin: 0.92, end: 1).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutBack),
    );
    _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (PlatformCompatibility.instance.legacyUi) return widget.child;
    return FadeTransition(
      opacity: _opacity,
      child: RepaintBoundary(
        child: ScaleTransition(
          scale: _scale,
          alignment: Alignment.center,
          child: widget.child,
        ),
      ),
    );
  }
}

/// 弹窗正文：长文本可滚动，颜色与更新公告正文一致。
class EchoDialogMessage extends StatelessWidget {
  const EchoDialogMessage(
    this.message, {
    super.key,
    this.color,
  });

  final String message;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    return SingleChildScrollView(
      child: EchoText(
        message,
        color: color ?? colors.onSurfaceVariantSummary,
        fontSize: EchoDialogSpec.messageFontSize,
        height: 1.45,
      ),
    );
  }
}

/// 所有业务弹窗共用的公告式骨架：图标标题行、可滚动正文、底部操作区。
class EchoDialogScaffold extends StatelessWidget {
  const EchoDialogScaffold({
    super.key,
    required this.title,
    required this.content,
    this.icon = Icons.info_outline,
    this.actions,
  });

  final String title;
  final Widget content;
  final IconData? icon;
  final Widget? actions;

  /// 公告同款通栏主按钮；文字在按钮内居中，字号和字重与登录、查看公告一致。
  static Widget fullWidthAction(
    BuildContext context, {
    required String label,
    required VoidCallback? onPressed,
    bool primary = true,
    bool hapticFeedback = true,
    bool compact = false,
    bool expand = true,
  }) {
    final button = EchoButton(
      onPressed: onPressed,
      compact: compact,
      hapticFeedback: hapticFeedback,
      colors:
          primary ? MiuixButtonDefaults.buttonColorsPrimary(context) : null,
      child: Center(
        child: EchoText(
          label,
          textAlign: TextAlign.center,
          fontSize: EchoDialogSpec.actionFontSize,
          fontWeight: EchoDialogSpec.actionFontWeight,
        ),
      ),
    );
    return expand ? SizedBox(width: double.infinity, child: button) : button;
  }

  /// 双按钮场景使用的靠右紧凑按钮；宽度只设下限，长文案会自动加宽。
  static Widget compactAction(
    BuildContext context, {
    required String label,
    required VoidCallback? onPressed,
    bool primary = true,
    bool hapticFeedback = true,
    double? width,
  }) {
    return ConstrainedBox(
      constraints: BoxConstraints(
        minWidth: width ?? EchoDialogSpec.compactActionWidth,
        minHeight: EchoDialogSpec.compactActionHeight,
      ),
      child: fullWidthAction(
        context,
        label: label,
        onPressed: onPressed,
        primary: primary,
        hapticFeedback: hapticFeedback,
        compact: true,
        expand: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final size = MediaQuery.sizeOf(context);
    // 动画必须包在 Dialog 外层：Dialog 的白色背景和圆角边框由其自身绘制，
    // 若只动画 child，白框会保持静止，而文字和按钮单独进场。
    return EchoDialogTransition(
      child: Dialog(
        insetPadding: const EdgeInsets.symmetric(
          horizontal: EchoUiSpec.spaceXl,
          vertical: EchoUiSpec.spaceXl,
        ),
        backgroundColor: colors.background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(EchoDialogSpec.cornerRadius),
        ),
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
                    if (icon != null) ...[
                      EchoIcon(
                        icon: icon!,
                        size: EchoUiSpec.iconSizeCard,
                        selected: true,
                      ),
                      const SizedBox(width: EchoUiSpec.spaceMd),
                    ],
                    Expanded(
                      child: EchoText(
                        title,
                        fontSize: EchoDialogSpec.titleFontSize,
                        fontWeight: EchoUiSpec.fontWeightTitle,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: EchoDialogSpec.titleMessageGap),
                Flexible(child: content),
                if (actions != null) ...[
                  const SizedBox(height: EchoDialogSpec.messageActionsGap),
                  actions!,
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class EchoConfirmDialog extends StatelessWidget {
  const EchoConfirmDialog({
    super.key,
    required this.title,
    required this.message,
    required this.confirmText,
    required this.cancelText,
    this.icon = Icons.info_outline,
    this.confirmButtonWidth,
  });

  final IconData icon;
  final String title;
  final String message;
  final String confirmText;
  final String cancelText;
  final double? confirmButtonWidth;

  @override
  Widget build(BuildContext context) {
    return EchoDialogScaffold(
      icon: icon,
      title: title,
      content: EchoDialogMessage(message),
      actions: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          EchoDialogScaffold.compactAction(
            context,
            label: cancelText,
            primary: false,
            onPressed: () => Navigator.of(context).pop(false),
          ),
          const SizedBox(width: EchoDialogSpec.actionGap),
          EchoDialogScaffold.compactAction(
            context,
            label: confirmText,
            width: confirmButtonWidth,
            onPressed: () => Navigator.of(context).pop(true),
          ),
        ],
      ),
    );
  }
}

class EchoAlertDialog<T> extends StatelessWidget {
  const EchoAlertDialog({
    super.key,
    required this.title,
    required this.message,
    required this.actionText,
    this.icon = Icons.info_outline,
    this.result,
  });

  final IconData icon;
  final String title;
  final String message;
  final String actionText;
  final T? result;

  @override
  Widget build(BuildContext context) {
    return EchoDialogScaffold(
      icon: icon,
      title: title,
      content: EchoDialogMessage(message),
      actions: EchoDialogScaffold.fullWidthAction(
        context,
        label: actionText,
        onPressed: () => Navigator.of(context).pop(result),
      ),
    );
  }
}
