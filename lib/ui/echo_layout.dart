import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'echo_glass_ui_scope.dart';

import '../core/adaptive_layout.dart';
import 'echo_ui.dart';

/// Liquid Glass 页面底色。
///
/// 玻璃材质只有在背后有内容时才会产生折射与高光；纯色 `surface` 会让底栏
/// 看起来像一层白色遮罩。这里用低饱和度的主色 / 次色光晕铺出可折射的环境，
/// 页面内容与底栏共享同一层背景。
class EchoGlassBackdrop extends StatelessWidget {
  const EchoGlassBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final dark = Theme.of(context).brightness == Brightness.dark;
    final surface = colors.surface;
    final topGlow = dark
        ? Color.alphaBlend(
            colors.primary.withValues(alpha: 0.22),
            surface,
          )
        : const Color(0xFFFFFFFF);
    final middleGlow = dark ? surface : const Color(0xFFF7FCFF);
    final bottomGlow = dark
        ? Color.alphaBlend(
            colors.secondary.withValues(alpha: 0.20),
            surface,
          )
        : const Color(0xFFF6F7F9);
    final ambientGlow = dark
        ? colors.primary.withValues(alpha: 0.20)
        : const Color(0xFFE6F7FF).withValues(alpha: 0.55);
    return Stack(
      fit: StackFit.expand,
      children: [
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [topGlow, middleGlow, bottomGlow],
              stops: const [0, 0.55, 1],
            ),
          ),
        ),
        Positioned(
          top: -140,
          right: -100,
          child: IgnorePointer(
            child: Container(
              width: 380,
              height: 380,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    ambientGlow,
                    ambientGlow.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

/// 二级页统一脚手架：Miuix 走原生顶栏，玻璃界面走 Liquid Glass 顶栏。
class EchoPageScaffold extends StatelessWidget {
  const EchoPageScaffold({
    super.key,
    required this.title,
    required this.content,
    this.leading,
  });

  final String title;
  final Widget? leading;
  final Widget Function(BuildContext context, EdgeInsets padding) content;

  @override
  Widget build(BuildContext context) {
    if (!EchoGlassUiScope.of(context)) {
      return MiuixScaffold(
        topBar: MiuixSmallTopAppBar(
          title: title,
          navigationIcon: leading,
        ),
        content: (padding) => content(context, padding),
      );
    }

    final colors = MiuixTheme.of(context).colors;
    return GlassScaffold(
      backgroundColor: colors.surface,
      extendBody: false,
      edgeFade: false,
      appBar: GlassAppBar(
        centerTitle: false,
        leading: leading,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        title: Text(
          title,
          style: TextStyle(
            fontFamily: 'MiSans',
            fontSize: EchoUiSpec.fontSizeTitle,
            fontWeight: EchoUiSpec.fontWeightTitle,
            color: colors.onSurface,
            decoration: TextDecoration.none,
          ),
        ),
      ),
      body: EchoGlassBackdrop(
        child: Builder(
          builder: (context) => content(context, EdgeInsets.zero),
        ),
      ),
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
    this.topPadding = 0,
  });

  final EdgeInsets scaffoldPadding;
  final BoxConstraints constraints;
  final Widget child;
  final double topPadding;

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
              EdgeInsets.fromLTRB(bodyPadding, topPadding, bodyPadding, 0),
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
/// Animated content switcher shared by the role control and profile sections.
///
/// Matches the role switch exactly: a short fade/slide with a small defocus,
/// and an optional size animation for content that changes height.
class EchoTabSwitcher extends StatelessWidget {
  const EchoTabSwitcher({
    super.key,
    required this.index,
    required this.children,
    this.expand = false,
  }) : assert(index >= 0 && index < children.length);

  final int index;
  final List<Widget> children;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final disableAnimations =
        MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final duration =
        disableAnimations ? Duration.zero : const Duration(milliseconds: 240);
    final switcher = AnimatedSwitcher(
      duration: duration,
      switchInCurve: Curves.easeOutCubic,
      switchOutCurve: Curves.easeInCubic,
      layoutBuilder: (currentChild, previousChildren) {
        return Stack(
          alignment: Alignment.topCenter,
          fit: expand ? StackFit.expand : StackFit.loose,
          children: [
            ...previousChildren,
            if (currentChild != null) currentChild,
          ],
        );
      },
      transitionBuilder: (child, animation) {
        final slide = Tween<Offset>(
          begin: const Offset(0.02, 0),
          end: Offset.zero,
        ).animate(animation);
        return AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) {
            final blur = (1 - animation.value) * 6;
            final faded = FadeTransition(
              opacity: animation,
              child: SlideTransition(position: slide, child: child),
            );
            if (blur < 0.05) return faded;
            return ImageFiltered(
              imageFilter: ui.ImageFilter.blur(
                sigmaX: blur,
                sigmaY: blur,
                tileMode: ui.TileMode.decal,
              ),
              child: faded,
            );
          },
        );
      },
      child: KeyedSubtree(key: ValueKey(index), child: children[index]),
    );
    if (expand) return switcher;
    return AnimatedSize(
      duration: duration,
      curve: Curves.easeOutCubic,
      alignment: Alignment.topCenter,
      child: switcher,
    );
  }
}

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
        if (glass && EchoGlassUiScope.of(context))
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
