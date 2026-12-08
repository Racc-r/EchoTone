import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../core/adaptive_layout.dart';
import 'echo_ui.dart';

/// 首页与二级页共用的响应式页面骨架。
///
/// 安全区、透明 Material、水平边距、内容最大宽度和底部留白统一取自
/// [AdaptiveLayout]，页面内容只关心自身业务组件，不再复制一套适配规则。
class EchoResponsiveBody extends StatelessWidget {
  const EchoResponsiveBody({
    super.key,
    required this.scaffoldPadding,
    required this.constraints,
    required this.child,
  });

  final EdgeInsets scaffoldPadding;
  final BoxConstraints constraints;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final bodyPadding = AdaptiveLayout.horizontalPadding(constraints);
    final bodyMaxWidth = AdaptiveLayout.contentMaxWidth(constraints);

    return SafeArea(
      top: false,
      left: true,
      right: true,
      bottom: false,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: scaffoldPadding +
              EdgeInsets.fromLTRB(bodyPadding, 0, bodyPadding, 0),
          child: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(
              width: bodyMaxWidth,
              height: double.infinity,
              child: child,
            ),
          ),
        ),
      ),
    );
  }
}

/// 输入区跟随键盘上移的共享 inset 容器。
///
/// `MiuixScaffold` 的内容内边距只处理系统安全区；输入法高度通过
/// [MediaQuery.viewInsetsOf] 单独提供给底部输入栏，避免首页与二级页各自复制一套键盘适配。
class EchoKeyboardInsetPadding extends StatelessWidget {
  const EchoKeyboardInsetPadding({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final keyboardInset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: keyboardInset),
      child: child,
    );
  }
}

/// 内容超出视口时才响应滚动；内容刚好放下时不允许空滑或回弹。
class EchoFitContentScrollPhysics extends ClampingScrollPhysics {
  const EchoFitContentScrollPhysics({super.parent});

  @override
  EchoFitContentScrollPhysics? buildParent(ScrollPhysics? ancestor) =>
      EchoFitContentScrollPhysics(parent: ancestor);

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) =>
      position.maxScrollExtent > 0;
}

/// 首页角色切换与二级页“设备 / 消息”切换共用的标签栏布局。
///
/// 标签栏高度、标签间距、分组卡片间距和下方可滚动业务区域统一复用同一套结构。
class EchoTabSection extends StatelessWidget {
  const EchoTabSection({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onSelected,
    required this.child,
    this.glass = false,
  });

  final List<String> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget child;
  final bool glass;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (glass)
          GlassAdaptiveScope(
            minQuality: GlassQuality.premium,
            initialQuality: GlassQuality.premium,
            child: GlassSegmentedControl(
              quality: GlassQuality.premium,
              segments: [for (final tab in tabs) GlassSegment(label: tab)],
              selectedIndex: selectedIndex,
              onSegmentSelected: onSelected,
              height: 42,
              borderRadius: GlassDefaults.capsuleRadius,
              indicatorBorderRadius: GlassDefaults.capsuleRadius,
              selectedTextStyle: TextStyle(
                fontFamily: 'MiSans',
                fontSize: 16,
                fontWeight: FontWeight.w600,
                color: colors.onSurface,
                decoration: TextDecoration.none,
              ),
              unselectedTextStyle: TextStyle(
                fontFamily: 'MiSans',
                fontSize: 16,
                fontWeight: FontWeight.w500,
                color: colors.onSurfaceVariantSummary,
                decoration: TextDecoration.none,
              ),
            ),
          )
        else
          MiuixTabRow(
            tabs: tabs,
            selectedTabIndex: selectedIndex,
            onTabSelected: onSelected,
          ),
        const SizedBox(height: EchoUiSpec.cardGap),
        Expanded(child: child),
      ],
    );
  }
}
