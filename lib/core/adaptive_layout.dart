import 'package:flutter/material.dart';

import 'app_preferences.dart';
import 'platform_compatibility.dart';

/// 手机、窄分屏与平板窗口共用的响应式布局基线。
class AdaptiveLayout {
  AdaptiveLayout._();

  static const double minTouchTarget = 48;
  static const double narrowBreakpoint = 360;
  static const double tabletBreakpoint = 600;
  static const double bottomBarSpacing = 8;
  static const double floatingNavBarHeight = 54;

  static MediaQueryData mediaQuery(BuildContext context) {
    final data = MediaQuery.of(context);
    final scale = data.textScaler.scale(1.0).clamp(0.85, 1.25).toDouble();
    return data.copyWith(textScaler: TextScaler.linear(scale));
  }

  static double horizontalPadding(BoxConstraints constraints) {
    final width = constraints.maxWidth;
    if (width <= narrowBreakpoint) return 12;
    if (width <= tabletBreakpoint) return 16;
    return 20;
  }

  static double contentMaxWidth(BoxConstraints constraints) {
    final width = constraints.maxWidth;
    if (width <= 520) return double.infinity;
    if (width <= 900) return 520;
    return 560;
  }

  static double bubbleMaxWidth(BoxConstraints constraints) {
    return (constraints.maxWidth * 0.72).clamp(220.0, 360.0).toDouble();
  }

  static EdgeInsets bottomBarPadding(BoxConstraints constraints) {
    final side = constraints.maxWidth <= narrowBreakpoint ? 16.0 : 28.0;
    return EdgeInsets.only(left: side, right: side, bottom: bottomBarSpacing);
  }

  static EdgeInsets floatingNavScrollPadding(
    BuildContext context,
    BoxConstraints constraints,
  ) {
    final legacy = PlatformCompatibility.instance.legacyUi;
    final floatingEnabled = AppPreferences.instance.floatingNavigationEnabled;
    if (legacy || !floatingEnabled || useSideNavigation(context, constraints)) {
      return EdgeInsets.zero;
    }
    final systemBottom = MediaQuery.viewPaddingOf(context).bottom;
    final navSpacing = bottomBarPadding(constraints).bottom;
    return EdgeInsets.only(
      bottom: floatingNavBarHeight + navSpacing + systemBottom + 32,
    );
  }

  static bool isLandscape(BuildContext context) {
    return MediaQuery.orientationOf(context) == Orientation.landscape;
  }

  static bool useSideNavigation(
    BuildContext context,
    BoxConstraints constraints,
  ) {
    return isLandscape(context) && constraints.maxWidth >= tabletBreakpoint;
  }
}
