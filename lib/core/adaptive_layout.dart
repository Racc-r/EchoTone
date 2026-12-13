import 'package:flutter/material.dart';

import '../ui/echo_glass_ui_scope.dart';
import 'platform_compatibility.dart';

/// 手机、窄分屏与平板窗口共用的响应式布局基线。
///
/// 布局只读取当前窗口约束与方向，不依赖屏幕整体尺寸；导航断点、内容限宽、
/// 气泡宽度和触控目标尺寸在这里统一维护，供首页与二级页复用。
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

  /// 底部导航在窄分屏里收窄两侧留白；底部间距沿用 Alpha 版导航位置。
  static EdgeInsets bottomBarPadding(BoxConstraints constraints) {
    final side = constraints.maxWidth <= narrowBreakpoint ? 16.0 : 28.0;
    return EdgeInsets.only(left: side, right: side, bottom: 24);
  }

  /// Glass 导航栏自身高度，与 [MiuixGlassNavigationBar] 默认高度保持一致。
  static const double floatingNavBarHeight = 54;

  /// 滚动内容在悬浮导航上方预留的收尾空间；只作为滚动终点内边距，不在导航后新增底衬。
  static EdgeInsets floatingNavScrollPadding(
    BuildContext context,
    BoxConstraints constraints,
  ) {
    final glassSideNavigation =
        EchoGlassUiScope.of(context) && useSideNavigationBar(context, constraints);
    if (PlatformCompatibility.instance.legacyUi ||
        (!EchoGlassUiScope.of(context) &&
            useSideNavigation(context, constraints))) {
      return EdgeInsets.zero;
    }
    final systemBottom = MediaQuery.viewPaddingOf(context).bottom;
    if (glassSideNavigation) {
      return EdgeInsets.only(bottom: systemBottom + 24);
    }
    final navBottomSpacing = bottomBarPadding(constraints).bottom;
    return EdgeInsets.only(
      bottom: floatingNavBarHeight + navBottomSpacing + systemBottom + 32,
    );
  }

  /// 当前窗口是否处于横屏。页面标题区在横屏进入滚动流，竖屏保持固定。
  static bool isLandscape(BuildContext context) {
    return MediaQuery.orientationOf(context) == Orientation.landscape;
  }

  /// 平板横屏（宽屏断点且处于横屏）使用侧边导航栏；手机竖屏、窄分屏保留底部导航。
  static bool useSideNavigation(
    BuildContext context,
    BoxConstraints constraints,
  ) {
    return isLandscape(context) && constraints.maxWidth >= tabletBreakpoint;
  }

  /// Liquid Glass 在横屏、平板与展开态折叠屏上使用左侧导航栏。
  static bool useSideNavigationBar(
    BuildContext context,
    BoxConstraints constraints,
  ) {
    return isLandscape(context) || constraints.maxWidth >= tabletBreakpoint;
  }
}
