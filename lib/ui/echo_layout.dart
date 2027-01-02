import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../core/adaptive_layout.dart';
import '../core/platform_compatibility.dart';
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

/// 内容超出视口时才响应滚动；到达顶部/底部时使用带弹簧感的超界回弹。
/// 低 Android 兼容模式下退回 Clamping，不启用新回弹效果。
class EchoFitContentScrollPhysics extends BouncingScrollPhysics {
  const EchoFitContentScrollPhysics({super.parent});

  ClampingScrollPhysics get _clamping => ClampingScrollPhysics(parent: parent);

  @override
  EchoFitContentScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      EchoFitContentScrollPhysics(parent: buildParent(ancestor));

  @override
  EchoFitContentScrollPhysics? buildParent(ScrollPhysics? ancestor) =>
      EchoFitContentScrollPhysics(parent: ancestor);

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) =>
      position.maxScrollExtent > 0;

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if (PlatformCompatibility.instance.legacyUi) {
      return _clamping.applyPhysicsToUserOffset(position, offset);
    }
    return super.applyPhysicsToUserOffset(position, offset);
  }

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    if (PlatformCompatibility.instance.legacyUi) {
      return _clamping.applyBoundaryConditions(position, value);
    }
    return super.applyBoundaryConditions(position, value);
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) {
    if (PlatformCompatibility.instance.legacyUi) {
      return _clamping.createBallisticSimulation(position, velocity);
    }
    return super.createBallisticSimulation(position, velocity);
  }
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

class _EchoLazyIndexedStackState extends State<EchoLazyIndexedStack>
    with SingleTickerProviderStateMixin {
  late final Set<int> _builtIndexes = {widget.index};
  late final AnimationController _controller;
  int _direction = 1;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
      value: 1,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant EchoLazyIndexedStack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.index != oldWidget.index) {
      _builtIndexes.add(widget.index);
      _direction = widget.index > oldWidget.index ? 1 : -1;
      final animationsDisabled =
          PlatformCompatibility.instance.legacyUi ||
          (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
      if (animationsDisabled) {
        _controller.value = 1;
      } else {
        _controller.forward(from: 0);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final content = Stack(
      alignment: AlignmentDirectional.topStart,
      children: List.generate(widget.children.length, (index) {
        final built = _builtIndexes.contains(index);
        return Offstage(
          offstage: index != widget.index,
          child: built ? widget.children[index] : const SizedBox.shrink(),
        );
      }),
    );
    return AnimatedBuilder(
      animation: _controller,
      child: content,
      builder: (context, child) {
        final progress = Curves.easeOutCubic.transform(_controller.value);
        if (progress >= 0.999) return child!;
        return Opacity(
          opacity: 0.35 + 0.65 * progress,
          child: Transform.translate(
            offset: Offset(_direction * 10 * (1 - progress), 0),
            child: child,
          ),
        );
      },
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
        EchoAnimatedTabRow(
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

/// 顶部标签栏：选中胶囊在标签之间平滑移动，内容区由 [EchoLazyIndexedStack]
/// 负责反向横滑与淡入；低 Android 兼容模式下直接跳转。
class EchoAnimatedTabRow extends StatefulWidget {
  const EchoAnimatedTabRow({
    super.key,
    required this.tabs,
    required this.selectedTabIndex,
    required this.onTabSelected,
    this.height = 42,
    this.minWidth = 76,
    this.maxWidth = 98,
    this.itemSpacing = 9,
    this.cornerRadius = 12,
  });

  final List<String> tabs;
  final int selectedTabIndex;
  final ValueChanged<int> onTabSelected;
  final double height;
  final double minWidth;
  final double maxWidth;
  final double itemSpacing;
  final double cornerRadius;

  @override
  State<EchoAnimatedTabRow> createState() => _EchoAnimatedTabRowState();
}

class _EchoAnimatedTabRowState extends State<EchoAnimatedTabRow> {
  final ScrollController _scrollController = ScrollController();
  int _lastSettled = -1;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  double _tabWidth(double available) {
    final count = widget.tabs.length;
    if (count == 0) return widget.minWidth;
    final width =
        (available - widget.itemSpacing * (count - 1)) / count;
    return width.clamp(widget.minWidth, widget.maxWidth).toDouble();
  }

  void _centerSelected(double available, double tabWidth) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !_scrollController.hasClients || widget.tabs.isEmpty) {
        return;
      }
      final index =
          widget.selectedTabIndex.clamp(0, widget.tabs.length - 1);
      final pitch = tabWidth + widget.itemSpacing;
      final target = (index * pitch - (available - tabWidth) / 2)
          .clamp(0.0, _scrollController.position.maxScrollExtent);
      final changed = _lastSettled >= 0 && _lastSettled != index;
      _lastSettled = index;
      final disabled =
          PlatformCompatibility.instance.legacyUi ||
          (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
      if (changed && !disabled) {
        await _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 275),
          curve: Curves.easeOutCubic,
        );
      } else {
        _scrollController.jumpTo(target);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final disabled =
        PlatformCompatibility.instance.legacyUi ||
        (MediaQuery.maybeDisableAnimationsOf(context) ?? false);
    return LayoutBuilder(
      builder: (context, constraints) {
        final available =
            constraints.hasBoundedWidth ? constraints.maxWidth : 0.0;
        final tabWidth = _tabWidth(available);
        _centerSelected(available, tabWidth);
        final totalWidth = widget.tabs.isEmpty
            ? 0.0
            : tabWidth * widget.tabs.length +
                widget.itemSpacing * (widget.tabs.length - 1);
        final selected = widget.tabs.isEmpty
            ? 0
            : widget.selectedTabIndex.clamp(0, widget.tabs.length - 1);
        final indicatorLeft = selected * (tabWidth + widget.itemSpacing);

        final content = SizedBox(
          width: totalWidth,
          height: widget.height,
          child: Stack(
            children: [
              AnimatedPositioned(
                duration: disabled
                    ? Duration.zero
                    : const Duration(milliseconds: 275),
                curve: Curves.easeOutCubic,
                left: indicatorLeft,
                top: 0,
                bottom: 0,
                width: tabWidth,
                child: DecoratedBox(
                  decoration: ShapeDecoration(
                    color: colors.surfaceContainer,
                    shape: MiuixSquircleBorder(
                      cornerRadius: widget.cornerRadius,
                    ),
                  ),
                ),
              ),
              Row(
                children: [
                  for (var i = 0; i < widget.tabs.length; i++) ...[
                    if (i > 0) SizedBox(width: widget.itemSpacing),
                    Semantics(
                      button: true,
                      selected: selected == i,
                      label: widget.tabs[i],
                      child: GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onTap: () => widget.onTabSelected(i),
                        child: Container(
                          width: tabWidth,
                          height: widget.height,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          alignment: Alignment.center,
                          child: MiuixText(
                            widget.tabs[i],
                            color: selected == i
                                ? colors.onBackground
                                : colors.onSurfaceVariantSummary,
                            fontSize: MiuixTheme.of(context)
                                .textStyles
                                .body1
                                .fontSize,
                            fontWeight:
                                selected == i ? FontWeight.bold : FontWeight.normal,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
        );
        return SizedBox(
          width: double.infinity,
          height: widget.height,
          child: ColoredBox(
            color: colors.surface,
            child: SingleChildScrollView(
              controller: _scrollController,
              scrollDirection: Axis.horizontal,
              physics: const ClampingScrollPhysics(),
              child: content,
            ),
          ),
        );
      },
    );
  }
}
