import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../core/adaptive_layout.dart';
import 'echo_ui.dart';

/// 首页与二级页共用的响应式页面骨架。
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
  final bool avoidKeyboard;
  final bool extendBehindBottomBar;

  @override
  Widget build(BuildContext context) {
    final bodyPadding = AdaptiveLayout.horizontalPadding(constraints);
    final bodyMaxWidth = AdaptiveLayout.contentMaxWidth(constraints);
    final keyboardInset =
        avoidKeyboard ? MediaQuery.viewInsetsOf(context).bottom : 0.0;
    final effectivePadding = extendBehindBottomBar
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
          padding: effectivePadding +
              EdgeInsets.fromLTRB(bodyPadding, 0, bodyPadding, keyboardInset),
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

/// 内容超出视口时才响应滚动。
class EchoFitContentScrollPhysics extends ClampingScrollPhysics {
  const EchoFitContentScrollPhysics({super.parent});

  @override
  EchoFitContentScrollPhysics? buildParent(ScrollPhysics? ancestor) =>
      EchoFitContentScrollPhysics(parent: ancestor);

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) =>
      position.maxScrollExtent > 0;
}

/// 全局滚动行为：所有未单独指定物理效果的页面都使用同一套规则。
class EchoAdaptiveScrollBehavior extends MaterialScrollBehavior {
  const EchoAdaptiveScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const EchoFitContentScrollPhysics();
}

/// 懒构建的标签页栈：首次进入只构建当前标签。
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
        MiuixGlassSegmentedTabRow(
          tabs: tabs,
          selectedIndex: selectedIndex,
          onSelect: onSelected,
        ),
        const SizedBox(height: EchoUiSpec.cardGap),
        Expanded(child: child),
      ],
    );
  }
}
