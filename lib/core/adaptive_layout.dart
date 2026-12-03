import 'package:flutter/material.dart';

/// HyperOS / 大屏窗口的响应式布局基线。
///
/// 标准依据小米澎湃OS开放平台：
/// - 大屏应用 UX 体验标准：组件限宽、分屏/浮窗连续运行、孔洞避让、外设输入。
/// - 大屏适配技术指南：按当前窗口宽高与配置变更布局，不依赖屏幕整体尺寸或旋转状态。
/// - 平板适配说明：横竖屏、分屏六种窗口场景下使用动态布局，文字与图标尺寸保持稳定。
class AdaptiveLayout {
  AdaptiveLayout._();

  static const double minTouchTarget = 48;
  static const double narrowBreakpoint = 360;
  static const double tabletBreakpoint = 600;

  /// 限制系统字体缩放范围，避免小窗、分屏或大字档下输入区、气泡和按钮溢出。
  static MediaQueryData mediaQuery(BuildContext context) {
    final data = MediaQuery.of(context);
    final scale = data.textScaler.scale(1.0).clamp(0.85, 1.25).toDouble();
    return data.copyWith(textScaler: TextScaler.linear(scale));
  }

  /// 按当前窗口宽度给出页面左右边距；多窗口场景只读取窗口约束。
  static double horizontalPadding(BoxConstraints constraints) {
    if (constraints.maxWidth <= narrowBreakpoint) return 16;
    if (constraints.maxWidth <= tabletBreakpoint) return 20;
    return 24;
  }

  /// 页面内容最大宽度，避免卡片、列表和输入区在平板/横屏被横向拉伸。
  static double contentMaxWidth(BoxConstraints constraints) {
    if (constraints.maxWidth <= 520) return double.infinity;
    if (constraints.maxWidth <= 900) return 520;
    return 560;
  }

  /// 消息气泡最大宽度：随窗口收窄，但保留最小可读宽度，并限制大屏过宽气泡。
  static double bubbleMaxWidth(BoxConstraints constraints) {
    return (constraints.maxWidth * 0.72).clamp(220.0, 360.0).toDouble();
  }

  /// 底部导航在窄分屏里收窄两侧留白，保证控件仍可点击。
  static EdgeInsets bottomBarPadding(BoxConstraints constraints) {
    final side = constraints.maxWidth <= narrowBreakpoint ? 16.0 : 28.0;
    return EdgeInsets.only(left: side, right: side, bottom: 24);
  }

  /// 平板横屏（宽屏断点且处于横屏）使用侧边导航栏；手机竖屏、窄分屏保留底部导航。
  static bool useSideNavigation(
    BuildContext context,
    BoxConstraints constraints,
  ) {
    return MediaQuery.orientationOf(context) == Orientation.landscape &&
        constraints.maxWidth >= tabletBreakpoint;
  }
}
