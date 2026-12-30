import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../core/adaptive_layout.dart';
import 'echo_ui.dart';

/// 首页大标题可折叠的单页滚动容器。
///
/// 当页面内容不足一屏时，滚动视图会缩到内容高度，导致没有滚动行程、顶栏
/// 收不到滚动通知；这里给内容补足 [minScrollRange] 的最小可滚动距离，
/// 同时不改变内容的正常布局。
class EchoCollapsiblePageScroll extends StatelessWidget {
  const EchoCollapsiblePageScroll({
    super.key,
    required this.padding,
    required this.child,
    this.physics,
    this.controller,
    this.minScrollRange = 0,
  });

  final EdgeInsetsGeometry padding;
  final Widget child;
  final ScrollPhysics? physics;
  final ScrollController? controller;
  final double minScrollRange;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final minHeight = constraints.hasBoundedHeight
            ? (constraints.maxHeight +
                      minScrollRange -
                      padding.vertical)
                  .clamp(0.0, double.infinity)
                  .toDouble()
            : 0.0;
        return SingleChildScrollView(
          controller: controller,
          padding: padding,
          physics: physics,
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: minHeight),
            child: child,
          ),
        );
      },
    );
  }
}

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
    this.avoidKeyboard = false,
    this.extendBehindBottomBar = false,
  });

  final EdgeInsets scaffoldPadding;
  final BoxConstraints constraints;
  final Widget child;

  /// 主页悬浮玻璃底栏需要让内容滚动到栏后，由玻璃材质采样；
  /// 二级页仍保留脚手架给出的底部安全区/底栏内边距。
  final bool extendBehindBottomBar;

  /// 表单页开启后，让滚动视口跟随输入法高度收缩，避免键盘弹出时只靠
  /// 输入框聚焦滚动，造成页面位移与恢复时的抖动。
  final bool avoidKeyboard;

  @override
  Widget build(BuildContext context) {
    final bodyPadding = AdaptiveLayout.horizontalPadding(constraints);
    final bodyMaxWidth = AdaptiveLayout.contentMaxWidth(constraints);
    final keyboardInset =
        avoidKeyboard ? MediaQuery.viewInsetsOf(context).bottom : 0.0;

    final effectiveScaffoldPadding = extendBehindBottomBar
        ? scaffoldPadding.copyWith(bottom: 0)
        : scaffoldPadding;

    return SafeArea(
      top: false,
      left: true,
      right: true,
      bottom: false,
      child: Material(
        type: MaterialType.transparency,
        child: Padding(
          padding: effectiveScaffoldPadding +
              EdgeInsets.fromLTRB(
                bodyPadding,
                0,
                bodyPadding,
                keyboardInset,
              ),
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

/// 全局滚动行为：所有未单独指定物理效果的页面都使用同一套“有溢出才滚动”规则。
class EchoAdaptiveScrollBehavior extends MaterialScrollBehavior {
  const EchoAdaptiveScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const EchoFitContentScrollPhysics();
}

/// 懒构建的标签页栈：首次进入只构建当前标签，访问过的标签保留状态，
/// 避免二级页进场时同时初始化消息、设备列表和远程面板三套重页面。
class EchoLazyIndexedStack extends StatefulWidget {
  const EchoLazyIndexedStack({
    super.key,
    required this.index,
    required this.children,
  });

  final int index;
  final List<Widget> children;

  @override
  State<EchoLazyIndexedStack> createState() => _EchoLazyIndexedStackState();
}

class _EchoLazyIndexedStackState extends State<EchoLazyIndexedStack> {
  late final Set<int> _builtIndexes = {widget.index};

  @override
  void didUpdateWidget(covariant EchoLazyIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      _builtIndexes.add(widget.index);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      alignment: AlignmentDirectional.topStart,
      children: List.generate(widget.children.length, (index) {
        final built = _builtIndexes.contains(index);
        return Offstage(
          offstage: index != widget.index,
          child: built ? widget.children[index] : const SizedBox.shrink(),
        );
      }),
    );
  }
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
  });

  final List<String> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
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
