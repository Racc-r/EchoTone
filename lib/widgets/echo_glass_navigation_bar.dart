// Miuix Flutter 移植版 - GlassNavigationBar
// 底栏动画与触控主要按 compose-miuix-ui/miuix v0.9.5-rc08 的
// GlassNavigationBar.kt、NavigationDragTarget.kt、GlassMotion.kt、
// GlassNavigationIndicator.kt、GlassPress.kt 对齐；同项目内拖动为
// 真机长按性能改回直接跟手，跨项目和松手仍保留 Compose 弹簧。
// SPDX-License-Identifier: Apache-2.0
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/src/theme/miuix/blur/miuix_backdrop.dart';
import 'package:flutter_miuix/src/theme/miuix/glass/miuix_glass_decoration.dart';
import 'package:flutter_miuix/src/theme/miuix/glass/miuix_glass_material.dart';
import 'package:flutter_miuix/src/theme/miuix/glass/miuix_glass_motion.dart';
import 'package:flutter_miuix/src/theme/miuix/glass/miuix_glass_navigation_geometry.dart';
import 'package:flutter_miuix/src/theme/miuix/glass/miuix_glass_shape.dart';
import 'package:flutter_miuix/src/theme/miuix/glass/miuix_glass_style.dart';
import 'package:flutter_miuix/src/theme/miuix/glass/internal/animation.dart';
import 'package:flutter_miuix/src/theme/miuix/theme/miuix_theme.dart';

/// 对应 Kotlin GlassNavigationItem。
@immutable
class EchoGlassNavigationItem {
  const EchoGlassNavigationItem({
    required this.icon,
    this.label,
    this.contentDescription,
  });
  final Widget icon;
  final String? label, contentDescription;
}

/// 对应 Kotlin GlassNavigationBarDefaults。
class EchoGlassNavigationBarDefaults {
  EchoGlassNavigationBarDefaults._();
  static const height = 54.0,
      actionSpacing = 12.0,
      iconSize = 25.0,
      labelSize = 11.0,
      largeLabelSize = 16.0,
      contentPaddingVertical = 6.0,
      contentPaddingHorizontal = 8.0,
      indicatorPaddingVertical = 3.0,
      indicatorOverhang = 5.0,
      pressedAlpha = .6;
}

/// 对应 Kotlin GlassNavigationBar，支持跨目的地拖动、可中断回弹、自适应双行标签与独立右侧动作按钮。
class EchoGlassNavigationBar extends StatefulWidget {
  const EchoGlassNavigationBar({
    super.key,
    required this.items,
    required this.selectedIndex,
    required this.onSelect,
    this.backdrop,
    this.defaultWindowInsetsPadding = false,
    this.style,
    this.material,
    this.alpha = 1,
    this.visible = true,
    this.height = 54,
    this.shape,
    this.stroke,
    this.showStroke = true,
    this.shadow = MiuixGlassShadows.floating,
    this.indicatorColor,
    this.indicatorPressedColor,
    this.selectedColor,
    this.unselectedColor,
    this.trailingAction,
    this.actionSpacing = EchoGlassNavigationBarDefaults.actionSpacing,
  });
  final List<EchoGlassNavigationItem> items;
  final int selectedIndex;
  final ValueChanged<int> onSelect;
  final MiuixBackdrop? backdrop;
  final bool defaultWindowInsetsPadding;
  final MiuixGlassStyle? style;
  final MiuixGlassMaterial? material;
  final double alpha, height, actionSpacing;
  final bool visible, showStroke;
  final MiuixGlassShape? shape;
  final MiuixGlassStroke? stroke;
  final MiuixGlassShadow? shadow;
  final Color? indicatorColor,
      indicatorPressedColor,
      selectedColor,
      unselectedColor;

  /// 可选的独立右侧动作控件（如搜索 [MiuixGlassIconButton]），与胶囊整体居中并共享显隐过渡。
  final Widget? trailingAction;
  @override
  State<EchoGlassNavigationBar> createState() => _EchoGlassNavigationBarState();
}

class _EchoGlassNavigationBarState extends State<EchoGlassNavigationBar>
    with TickerProviderStateMixin {
  late final _show = AnimationController.unbounded(
    vsync: this,
    value: widget.visible ? 1 : 0,
  );
  late final _left = AnimationController.unbounded(vsync: this);
  late final _right = AnimationController.unbounded(vsync: this);
  late final _pressScale = AnimationController.unbounded(
    vsync: this,
    value: 1.0,
  );
  late final _indicatorFill = AnimationController.unbounded(
    vsync: this,
    value: 0.0,
  );
  final _key = GlobalKey();
  final _controllers = <AnimationController>[];
  @override
  void initState() {
    super.initState();
    _controllers.addAll([
      _show,
      _left,
      _right,
      _pressScale,
      _indicatorFill,
    ]);
  }

  Timer? _timer;
  int? _pointer;
  final _pressedIndex = ValueNotifier<int>(-1);
  set _pressed(int value) => _pressedIndex.value = value;
  double _width = 0;
  double _dragDownX = 0;
  double _dragLastX = 0;
  double _dragSelectionX = 0;
  double _dragPickedLeft = 0;
  double _dragSlotWidth = 0;
  int _dragCurrent = 0;
  double? _dragGrabOffset;
  double _devicePixelRatio = 1.0;
  double _touchSlop = kTouchSlop;
  double? _leftTarget;
  double? _rightTarget;
  late final _indicatorAnimation = Listenable.merge([_left, _right]);
  bool _positioned = false;
  bool _dragging = false;
  bool get _disabledMotion =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  bool get _interactionEnabled =>
      widget.visible && _show.value > MiuixGlassMotion.navHideScale;
  int get _index => widget.items.isEmpty
      ? 0
      : widget.selectedIndex.clamp(0, widget.items.length - 1);
  double get _slot =>
      (_width - 16).clamp(0.0, double.infinity) /
      math.max(1, widget.items.length);
  bool get _rtl => Directionality.of(context) == TextDirection.rtl;
  double _leftFor(int index, double slot) =>
      8 + (_rtl ? widget.items.length - 1 - index : index) * slot - 5;
  double leftOf(int index) => _leftFor(index, _slot);
  int _itemAt(double x, double slot) {
    final raw = ((x - 8) / math.max(slot, .01)).floor().clamp(
          0,
          widget.items.length - 1,
        );
    return _rtl ? widget.items.length - 1 - raw : raw;
  }

  void _activate(int index) {
    if (!_interactionEnabled) return;
    widget.onSelect(index);
  }

  void _move(double left, double right) {
    final rightwards = left > _left.value;
    _animateIndicator(
      left,
      right,
      MiuixGlassMotion.edgeSpring(!rightwards),
      MiuixGlassMotion.edgeSpring(rightwards),
    );
  }

  void _snapIndicator(double left, double right) {
    _leftTarget = left;
    _rightTarget = right;
    _left.value = left;
    _right.value = right;
  }

  void _animateIndicator(
    double left,
    double right,
    SpringDescription leftSpring,
    SpringDescription rightSpring,
  ) {
    // 与 Compose Animatable 的 targetValue 检查一致：目标未变时不重启弹簧，
    // 保留当前速度和回弹。
    if (_leftTarget == left && _rightTarget == right) return;
    _leftTarget = left;
    _rightTarget = right;
    animateGlassTo(
      _left,
      left,
      leftSpring,
      disableAnimations: _disabledMotion,
    );
    animateGlassTo(
      _right,
      right,
      rightSpring,
      disableAnimations: _disabledMotion,
    );
  }

  void _settleIndicator() {
    _move(leftOf(_index), leftOf(_index) + _slot + 10);
  }

  /// 同一项目内跟手时直接更新胶囊位置。
  ///
  /// Compose 的 navDragFollow 弹簧虽然更接近源码，但在本机高刷新率长按拖动时
  /// 会在每个指针事件上重建两条 SpringSimulation，造成明显掉帧甚至卡住；
  /// 跨项目和松手仍保留 Compose 的边弹簧/速度回弹。
  void _followIndicatorDirectly(double left, double right) {
    _leftTarget = left;
    _rightTarget = right;
    if (_left.value != left) _left.value = left;
    if (_right.value != right) _right.value = right;
  }

  void _animatePressed(bool pressed) {
    final height = math.max(1.0, widget.height - 6);
    animateGlassTo(
      _pressScale,
      pressed ? MiuixGlassMotion.pressScale(height) : 1.0,
      pressed ? MiuixGlassMotion.pressDown : MiuixGlassMotion.pressUp,
      disableAnimations: _disabledMotion,
    );
    animateGlassTo(
      _indicatorFill,
      pressed ? 1.0 : 0.0,
      pressed ? MiuixGlassMotion.navPressEnter : MiuixGlassMotion.navPressExit,
      disableAnimations: _disabledMotion,
    );
  }

  @override
  void didUpdateWidget(EchoGlassNavigationBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.visible != widget.visible) {
      _timer?.cancel();
      void run() {
        if (mounted) {
          animateGlassTo(
            _show,
            widget.visible ? 1 : 0,
            MiuixGlassMotion.navShowHide,
            disableAnimations: _disabledMotion,
          );
        }
      }

      if (widget.visible && !_disabledMotion) {
        _timer = Timer(MiuixGlassMotion.navShowDelay, run);
      } else {
        run();
      }
      if (!widget.visible) {
        _pointer = null;
        _dragging = false;
        _pressed = -1;
        _dragGrabOffset = null;
        _animatePressed(false);
        _positioned = false;
      }
    }
    if (oldWidget.items.length != widget.items.length) {
      _positioned = false;
      _pointer = null;
      _dragging = false;
      _pressed = -1;
      _dragGrabOffset = null;
      _leftTarget = null;
      _rightTarget = null;
      _animatePressed(false);
    }
    if (oldWidget.selectedIndex != widget.selectedIndex &&
        _pointer == null &&
        _width > 0) {
      _move(leftOf(_index), leftOf(_index) + _slot + 10);
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    _pointer = null;
    _pressedIndex.dispose();
    for (final controller in _controllers) {
      controller.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _devicePixelRatio = MediaQuery.devicePixelRatioOf(context);
    _touchSlop = MediaQuery.maybeGestureSettingsOf(context)?.touchSlop ??
        (Theme.of(context).platform == TargetPlatform.android
            ? 8.0
            : kTouchSlop);
  }

  double _x(Offset global) =>
      (_key.currentContext!.findRenderObject() as RenderBox)
          .globalToLocal(global)
          .dx;

  @override
  Widget build(BuildContext context) {
    if (widget.items.isEmpty) return const SizedBox.shrink();
    final theme = MiuixTheme.of(context),
        dark = theme.colors.background.computeLuminance() < .5;
    final neutral = dark ? Colors.white : Colors.black;
    final fontSize =
        MediaQuery.textScalerOf(context).scale(1) >= 1.6 ? 16.0 : 11.0;
    Widget wrapAnimated(Widget child, {double? hiddenWidth}) {
      final double bottomInset = widget.defaultWindowInsetsPadding
          ? (() {
              final navBottom = MediaQuery.viewPaddingOf(context).bottom;
              final isIos = Theme.of(context).platform == TargetPlatform.iOS;
              if (isIos) return 36.0;
              return navBottom == 0 ? 32.0 : 16.0 + navBottom;
            })()
          : 0.0;
      final Widget animated = AnimatedBuilder(
        animation: _show,
        child: child,
        builder: (context, child) {
          final progress = _show.value.clamp(0.0, 1.0);
          if (!widget.visible && progress < .001) {
            return SizedBox(width: hiddenWidth, height: widget.height);
          }
          return IgnorePointer(
            ignoring: !_interactionEnabled,
            child: ExcludeSemantics(
              excluding: !_interactionEnabled,
              child: Opacity(
                opacity: progress,
                child: Transform.scale(
                  scale: .6 + .4 * progress,
                  child: ImageFiltered(
                    enabled: progress < .999,
                    imageFilter: ui.ImageFilter.blur(
                      sigmaX: (1 - progress) * 18,
                      sigmaY: (1 - progress) * 18,
                    ),
                    child: child!,
                  ),
                ),
              ),
            ),
          );
        },
      );
      return bottomInset > 0
          ? Padding(
              padding: EdgeInsets.only(bottom: bottomInset),
              child: animated,
            )
          : animated;
    }

    Widget buildCapsule(BoxConstraints constraints) {
      final width = constraints.maxWidth.isFinite
          ? constraints.maxWidth
          : widget.items.length * 80.0;
      if (_width != width || !_positioned) {
        _width = width;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || widget.items.isEmpty) return;
          if (!_positioned) {
            _snapIndicator(
              leftOf(_index),
              leftOf(_index) + _slot + 10,
            );
            _positioned = true;
          } else if (!_dragging && _pointer == null) {
            _move(leftOf(_index), leftOf(_index) + _slot + 10);
          }
        });
      }
      final restColor =
          widget.indicatorColor ?? neutral.withValues(alpha: dark ? .12 : .06);
      final pressedColor = widget.indicatorPressedColor ??
          neutral.withValues(alpha: dark ? .26 : .16);
      return SizedBox(
        width: width,
        child: Listener(
          key: _key,
          onPointerDown: (event) {
            if (!_interactionEnabled || _pointer != null) return;
            final width = _width;
            if (width <= 16) return;
            _pointer = event.pointer;
            final x = _x(event.position);
            _dragSlotWidth = _slot;
            final index = _itemAt(x, _dragSlotWidth);
            _pressed = index;
            _dragDownX = x;
            _dragLastX = x;
            _dragSelectionX = x;
            _dragPickedLeft = _leftFor(index, _dragSlotWidth);
            _dragCurrent = index;
            _dragGrabOffset = null;
            _dragging = true;
            _animatePressed(true);
            _move(
              _dragPickedLeft,
              _dragPickedLeft + _dragSlotWidth + 10,
            );
          },
          onPointerMove: (event) {
            if (_pointer != event.pointer) return;
            final x = _x(event.position);
            final delta = x - _dragLastX;
            _dragLastX = x;
            _dragSelectionX += delta;
            if (_dragGrabOffset == null) {
              if ((_dragSelectionX - _dragDownX).abs() < _touchSlop) {
                _pressed = _itemAt(_dragSelectionX, _dragSlotWidth);
                return;
              }
              _dragGrabOffset = _dragDownX - _dragPickedLeft;
            }
            final chipWidth = _slot + 10;
            final maxLeft = math.max(0.0, _width - chipWidth);
            final chipLeft =
                (x - _dragGrabOffset!).clamp(0.0, maxLeft).toDouble();
            final next = _itemAt(_dragSelectionX, _dragSlotWidth);
            final target = miuixGlassNavigationDragTarget(
              left: chipLeft,
              width: chipWidth,
              containerWidth: _width,
              delta: delta,
              changedItem: next != _dragCurrent,
              devicePixelRatio: _devicePixelRatio,
            );
            // 同项内跟手直接同步，避免长按拖动持续创建弹簧造成掉帧/卡死；
            // 跨项仍用 Compose 的前/后缘不同阻尼弹簧，松手仍按边弹簧回弹。
            if (target.following) {
              _followIndicatorDirectly(target.left, target.right);
            } else {
              _animateIndicator(
                target.left,
                target.right,
                MiuixGlassMotion.edgeSpring(!target.movingRight),
                MiuixGlassMotion.edgeSpring(target.movingRight),
              );
            }
            _dragCurrent = next;
            _pressed = next;
          },
          onPointerUp: (e) {
            if (_pointer != e.pointer) return;
            final x = _x(e.position);
            _dragSelectionX += x - _dragLastX;
            _dragLastX = x;
            final target = _itemAt(_dragSelectionX, _dragSlotWidth);
            _pointer = null;
            _dragging = false;
            _pressed = -1;
            _dragGrabOffset = null;
            _animatePressed(false);
            // Compose 在抬起时先提交最终选中项，随后由动画状态把胶囊回弹
            // 到该项的标准宽度；保留当前速度实现甩动回弹。
            widget.onSelect(target);
            _move(leftOf(target), leftOf(target) + _slot + 10);
          },
          onPointerCancel: (e) {
            if (_pointer != e.pointer) return;
            _pointer = null;
            _dragging = false;
            _pressed = -1;
            _dragGrabOffset = null;
            _animatePressed(false);
            _settleIndicator();
          },
          child: DecoratedBox(
            decoration: ShapeDecoration(
              color: dark ? const Color(0xFF2C2C2C) : Colors.white,
              shape: StadiumBorder(
                side: widget.showStroke
                    ? BorderSide(
                        color: dark
                            ? Colors.white.withValues(alpha: 0.10)
                            : Colors.black.withValues(alpha: 0.06),
                        width: 0.5,
                      )
                    : BorderSide.none,
              ),
              shadows: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.05),
                  blurRadius: 24,
                  offset: Offset.zero,
                ),
              ],
            ),
            child: RepaintBoundary(
              child: IntrinsicHeight(
                child: Stack(
                  children: [
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: Stack(
                          children: [
                            AnimatedBuilder(
                              animation: Listenable.merge([
                                _indicatorAnimation,
                                _pressScale,
                                _indicatorFill,
                              ]),
                              builder: (context, _) {
                                final bounds =
                                    miuixGlassNavigationIndicatorBounds(
                                  _left.value,
                                  _right.value,
                                  width,
                                  3,
                                );
                                final fill = _indicatorFill.value.clamp(
                                  0.0,
                                  1.0,
                                );
                                final color =
                                    Color.lerp(restColor, pressedColor, fill)!;
                                return Positioned(
                                  left: bounds.dx,
                                  right: math.max(0, width - bounds.dy),
                                  top: 3,
                                  bottom: 3,
                                  child: Transform.scale(
                                    scale: _pressScale.value,
                                    child: DecoratedBox(
                                      decoration: ShapeDecoration(
                                        shape: const StadiumBorder(),
                                        color: color,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ],
                        ),
                      ),
                    ),
                    ConstrainedBox(
                      constraints: BoxConstraints(minHeight: widget.height),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            for (var i = 0; i < widget.items.length; i++)
                              Expanded(
                                child: _EchoGlassNavigationItemView(
                                  key: ValueKey('echo-nav-item-$i'),
                                  item: widget.items[i],
                                  position: i,
                                  selected: i == _index,
                                  pressedIndexListenable: _pressedIndex,
                                  interactionEnabled: _interactionEnabled,
                                  tint: (i == _index
                                          ? widget.selectedColor
                                          : widget.unselectedColor) ??
                                      theme.colors.onBackground,
                                  labelFontSize: fontSize,
                                  height: widget.height,
                                  onSelect: _activate,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }

    if (widget.trailingAction == null) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth.isFinite
              ? constraints.maxWidth
              : widget.items.length * 80.0;
          return wrapAnimated(buildCapsule(constraints), hiddenWidth: width);
        },
      );
    }
    return wrapAnimated(
      Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Flexible(
            child: LayoutBuilder(
              builder: (context, constraints) => buildCapsule(constraints),
            ),
          ),
          SizedBox(width: widget.actionSpacing),
          widget.trailingAction!,
        ],
      ),
    );
  }
}

/// 单个导航项：按 Compose GlassNavigationBarItemContent 使用 Tab 语义、
/// 松开 Enter/空格激活、150ms 文字着色/按压淡出，并在按压/选中时驱动图标透明度。
class _EchoGlassNavigationItemView extends StatelessWidget {
  const _EchoGlassNavigationItemView({
    super.key,
    required this.item,
    required this.position,
    required this.selected,
    required this.pressedIndexListenable,
    required this.interactionEnabled,
    required this.tint,
    required this.labelFontSize,
    required this.height,
    required this.onSelect,
  });

  final EchoGlassNavigationItem item;
  final int position;
  final bool selected;
  final ValueListenable<int> pressedIndexListenable;
  final bool interactionEnabled;
  final Color tint;
  final double labelFontSize;
  final double height;
  final ValueChanged<int> onSelect;

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    final key = event.logicalKey;
    final activationKey = key == LogicalKeyboardKey.enter ||
        key == LogicalKeyboardKey.numpadEnter ||
        key == LogicalKeyboardKey.space;
    if (!activationKey) return KeyEventResult.ignored;
    if (event is KeyUpEvent && interactionEnabled) onSelect(position);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final label = item.label;
    final content = ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: EchoGlassNavigationBarDefaults.indicatorOverhang,
          vertical: EchoGlassNavigationBarDefaults.contentPaddingVertical,
        ),
        child: Center(
          child: ValueListenableBuilder<int>(
            valueListenable: pressedIndexListenable,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                SizedBox.square(
                  dimension: EchoGlassNavigationBarDefaults.iconSize,
                  child: IconTheme.merge(
                    data: IconThemeData(
                      color: tint,
                      size: EchoGlassNavigationBarDefaults.iconSize,
                    ),
                    child: item.icon,
                  ),
                ),
                if (label != null)
                  TweenAnimationBuilder<Color?>(
                    tween: ColorTween(end: tint),
                    duration: MiuixGlassMotion.navContentDuration,
                    curve: MiuixGlassMotion.navContentCurve,
                    builder: (context, color, child) => Text(
                      label,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                      overflow: TextOverflow.ellipsis,
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontSize: labelFontSize,
                        color: color ?? tint,
                        height: 1.2,
                      ),
                    ),
                  ),
              ],
            ),
            builder: (context, pressedIndex, child) => AnimatedOpacity(
              opacity: pressedIndex == position
                  ? EchoGlassNavigationBarDefaults.pressedAlpha
                  : 1,
              duration: MiuixGlassMotion.navContentDuration,
              curve: MiuixGlassMotion.navContentCurve,
              child: child,
            ),
          ),
        ),
      ),
    );

    final child = MouseRegion(
      cursor: interactionEnabled
          ? SystemMouseCursors.click
          : SystemMouseCursors.basic,
      child: content,
    );
    if (!interactionEnabled) return ExcludeSemantics(child: child);
    return Semantics(
      container: true,
      explicitChildNodes: false,
      label: item.contentDescription ?? label,
      selected: selected,
      inMutuallyExclusiveGroup: true,
      role: SemanticsRole.tab,
      enabled: true,
      onTap: () => onSelect(position),
      child: Focus(
        canRequestFocus: true,
        onKeyEvent: _handleKeyEvent,
        child: child,
      ),
    );
  }
}
