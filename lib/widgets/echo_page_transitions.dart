// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:ui' show clampDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';

/// EchoTone 原有 HyperOS 风格二级页进出场转场。
///
/// 预测性返回手势进行中时不使用该转场；普通 push、按钮返回和系统返回键
/// 仍保持这里的横向滑动与视差效果。
class EchoHyperOsPageTransitionsBuilder extends PageTransitionsBuilder {
  const EchoHyperOsPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final openCurve = CurvedAnimation(
      parent: animation,
      curve: MiuixMotion.standardDecelerate,
      reverseCurve: MiuixMotion.standardAccelerate,
    );
    final coverCurve = CurvedAnimation(
      parent: secondaryAnimation,
      curve: MiuixMotion.standardDecelerate,
      reverseCurve: MiuixMotion.standardAccelerate,
    );

    return RepaintBoundary(
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(openCurve),
        child: SlideTransition(
          position: Tween<Offset>(
            begin: Offset.zero,
            end: const Offset(-0.12, 0),
          ).animate(coverCurve),
          child: RepaintBoundary(child: child),
        ),
      ),
    );
  }
}

/// 保留 Flutter 官方 Android 预测性返回共享元素卡片动画，同时：
///
/// 1. 非手势的普通进出场继续使用 [EchoHyperOsPageTransitionsBuilder]；
/// 2. 允许在二级页入场动画尚未结束时开始侧滑，并从当前入场进度继续
///    跟随手指返回，避免刚进入页面立即侧滑时没有预测动画。
class EchoPredictiveBackPageTransitionsBuilder extends PageTransitionsBuilder {
  const EchoPredictiveBackPageTransitionsBuilder({
    this.fallbackTransitionBuilder = const EchoHyperOsPageTransitionsBuilder(),
  });

  /// 非预测性返回手势期间使用的普通页面转场。
  final PageTransitionsBuilder fallbackTransitionBuilder;

  @override
  Duration get transitionDuration =>
      fallbackTransitionBuilder.transitionDuration;

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return _EchoPredictiveBackGestureDetector(
      route: route,
      builder: (
        BuildContext context,
        _EchoPredictiveBackPhase phase,
        PredictiveBackEvent? startBackEvent,
        PredictiveBackEvent? currentBackEvent,
      ) {
        if (route.popGestureInProgress) {
          return _EchoPredictiveBackSharedElementPageTransition(
            animation: animation,
            phase: phase,
            secondaryAnimation: secondaryAnimation,
            startBackEvent: startBackEvent,
            currentBackEvent: currentBackEvent,
            child: child,
          );
        }

        return fallbackTransitionBuilder.buildTransitions(
          route,
          context,
          animation,
          secondaryAnimation,
          child,
        );
      },
    );
  }
}

typedef _EchoPredictiveBackGestureDetectorWidgetBuilder = Widget Function(
  BuildContext context,
  _EchoPredictiveBackPhase phase,
  PredictiveBackEvent? startBackEvent,
  PredictiveBackEvent? currentBackEvent,
);

enum _EchoPredictiveBackPhase {
  idle,
  start,
  update,
  commit,
  cancel,
}

class _EchoPredictiveBackGestureDetector extends StatefulWidget {
  const _EchoPredictiveBackGestureDetector({
    required this.route,
    required this.builder,
  });

  final _EchoPredictiveBackGestureDetectorWidgetBuilder builder;
  final PageRoute<dynamic> route;

  @override
  State<_EchoPredictiveBackGestureDetector> createState() =>
      _EchoPredictiveBackGestureDetectorState();
}

class _EchoPredictiveBackGestureDetectorState
    extends State<_EchoPredictiveBackGestureDetector>
    with WidgetsBindingObserver {
  _EchoPredictiveBackPhase _phase = _EchoPredictiveBackPhase.idle;
  PredictiveBackEvent? _startBackEvent;
  PredictiveBackEvent? _currentBackEvent;

  /// 入场动画未结束时被手势打断，需要从当前进度而不是 1.0 开始跟手返回。
  double _gestureStartRouteValue = 1;

  bool get _canStartGesture {
    final route = widget.route;
    if (!route.isCurrent ||
        route.isFirst ||
        route.willHandlePopInternally ||
        route.popDisposition == RoutePopDisposition.doNotPop) {
      return false;
    }

    final animation = route.animation;
    if (animation == null) return false;

    // 已完成入场时沿用 Flutter 对 PopScope、WillPop 等拦截条件的判断。
    if (animation.isCompleted) {
      return route.popGestureEnabled;
    }

    // 入场 forward 过程中允许打断；退出 reverse 过程中不重复接管。
    return animation.status == AnimationStatus.forward;
  }

  void _setPhase(_EchoPredictiveBackPhase phase) {
    if (_phase != phase && mounted) {
      setState(() => _phase = phase);
    }
  }

  void _setStartEvent(PredictiveBackEvent? event) {
    if (_startBackEvent != event && mounted) {
      setState(() => _startBackEvent = event);
    }
  }

  void _setCurrentEvent(PredictiveBackEvent? event) {
    if (_currentBackEvent != event && mounted) {
      setState(() => _currentBackEvent = event);
    }
  }

  @override
  bool handleStartBackGesture(PredictiveBackEvent backEvent) {
    if (backEvent.isButtonEvent || !_canStartGesture) {
      return false;
    }

    _gestureStartRouteValue = widget.route.animation?.value ?? 1;
    widget.route.handleStartBackGesture(progress: _gestureStartRouteValue);
    _setPhase(_EchoPredictiveBackPhase.start);
    _setStartEvent(backEvent);
    _setCurrentEvent(backEvent);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    _setPhase(_EchoPredictiveBackPhase.update);

    final progress = clampDouble(
      _gestureStartRouteValue * (1 - backEvent.progress),
      0,
      1,
    );
    widget.route.handleUpdateBackGestureProgress(progress: progress);
    _setCurrentEvent(backEvent);
  }

  @override
  void handleCancelBackGesture() {
    _setPhase(_EchoPredictiveBackPhase.cancel);
    widget.route.handleCancelBackGesture();
    _setStartEvent(null);
    _setCurrentEvent(null);
  }

  @override
  void handleCommitBackGesture() {
    _setPhase(_EchoPredictiveBackPhase.commit);
    widget.route.handleCommitBackGesture();
    _setStartEvent(null);
    _setCurrentEvent(null);
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final effectivePhase = widget.route.popGestureInProgress
        ? _phase
        : _EchoPredictiveBackPhase.idle;
    return widget.builder(
      context,
      effectivePhase,
      _startBackEvent,
      _currentBackEvent,
    );
  }
}

/// Android 预测性返回共享元素转场。
///
/// 实现参考 Flutter 3.50 的 `PredictiveBackPageTransitionsBuilder`，
/// 保留官方卡片缩放、圆角和提交动画；仅替换非手势回退转场并放宽入场中
/// 断限制。
class _EchoPredictiveBackSharedElementPageTransition extends StatefulWidget {
  const _EchoPredictiveBackSharedElementPageTransition({
    required this.animation,
    required this.secondaryAnimation,
    required this.phase,
    required this.startBackEvent,
    required this.currentBackEvent,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final _EchoPredictiveBackPhase phase;
  final PredictiveBackEvent? startBackEvent;
  final PredictiveBackEvent? currentBackEvent;
  final Widget child;

  @override
  State<_EchoPredictiveBackSharedElementPageTransition> createState() =>
      _EchoPredictiveBackSharedElementPageTransitionState();
}

class _EchoPredictiveBackSharedElementPageTransitionState
    extends State<_EchoPredictiveBackSharedElementPageTransition>
    with SingleTickerProviderStateMixin {
  static const double _kMinScale = 0.90;
  static const double _kDivisionFactor = 20.0;
  static const double _kMargin = 8.0;
  static const double _kYPositionFactor = 0.1;

  static const int _kCommitMilliseconds = 400;
  static const Curve _kCurve = Curves.easeInOutCubicEmphasized;
  static const Interval _kCommitInterval = Interval(
    0.0,
    _kCommitMilliseconds /
        FadeForwardsPageTransitionsBuilder.kTransitionMilliseconds,
    curve: _kCurve,
  );

  static const double _kDeviceBorderRadius = 32.0;

  final Tween<double> _borderRadiusTween =
      Tween<double>(begin: 0.0, end: _kDeviceBorderRadius);
  final Tween<double> _opacityTween = Tween<double>(begin: 1.0, end: 0.0);
  final Tween<double> _scaleTween = Tween<double>(begin: 1.0, end: _kMinScale);

  final ProxyAnimation _commitAnimation = ProxyAnimation();
  final ProxyAnimation _bounceAnimation = ProxyAnimation();
  double _lastBounceAnimationValue = 0.0;
  final ProxyAnimation _animation = ProxyAnimation();

  CurvedAnimation? _curvedAnimation;
  CurvedAnimation? _curvedAnimationReversed;
  late Animation<Offset> _positionAnimation;
  Offset _lastDrag = Offset.zero;
  Size _screenSize = Size.zero;
  BorderRadiusGeometry? _displayCornerRadii;

  double _getYShiftPosition(double screenHeight) {
    final double startTouchY = widget.startBackEvent?.touchOffset?.dy ?? 0;
    final double currentTouchY = widget.currentBackEvent?.touchOffset?.dy ?? 0;
    final double rawYShift = currentTouchY - startTouchY;
    final double easedYShift = Curves.easeOut.transform(
          clampDouble(rawYShift.abs() / screenHeight, 0.0, 1.0),
        ) *
        rawYShift.sign *
        (screenHeight / _kDivisionFactor - _kMargin);

    return clampDouble(easedYShift, -screenHeight / 10, screenHeight / 10);
  }

  void _updateAnimations(Size screenSize) {
    _animation.parent = switch (widget.phase) {
      _EchoPredictiveBackPhase.commit => _curvedAnimationReversed,
      _ => widget.animation,
    };

    _bounceAnimation.parent = switch (widget.phase) {
      _EchoPredictiveBackPhase.commit => Tween<double>(
          begin: 0.0,
          end: _lastBounceAnimationValue,
        ).animate(_curvedAnimation!),
      _ => ReverseAnimation(widget.animation),
    };

    _commitAnimation.parent = switch (widget.phase) {
      _EchoPredictiveBackPhase.commit => _animation,
      _ => kAlwaysDismissedAnimation,
    };

    final double xShift = screenSize.width / _kDivisionFactor - _kMargin;
    _positionAnimation = _animation.drive(switch (widget.phase) {
      _EchoPredictiveBackPhase.commit => Tween<Offset>(
          begin: _lastDrag,
          end: Offset(screenSize.height * _kYPositionFactor, 0.0),
        ),
      _ => Tween<Offset>(
          begin: switch (widget.currentBackEvent?.swipeEdge) {
            SwipeEdge.left =>
              Offset(xShift, _getYShiftPosition(screenSize.height)),
            SwipeEdge.right =>
              Offset(-xShift, _getYShiftPosition(screenSize.height)),
            null => Offset(xShift, _getYShiftPosition(screenSize.height)),
          },
          end: Offset.zero,
        ),
    });
  }

  void _updateCurvedAnimations() {
    _curvedAnimation?.dispose();
    _curvedAnimationReversed?.dispose();
    _curvedAnimation =
        CurvedAnimation(parent: widget.animation, curve: _kCommitInterval);
    _curvedAnimationReversed = CurvedAnimation(
      parent: ReverseAnimation(widget.animation),
      curve: _kCommitInterval,
    );
  }

  @override
  void didUpdateWidget(
    _EchoPredictiveBackSharedElementPageTransition oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);

    if (widget.animation != oldWidget.animation) {
      _updateCurvedAnimations();
    }
    if (widget.phase != oldWidget.phase &&
        widget.phase == _EchoPredictiveBackPhase.commit) {
      _updateAnimations(_screenSize);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _screenSize = MediaQuery.sizeOf(context);
    _displayCornerRadii = MediaQuery.displayCornerRadiiOf(context);
    _updateCurvedAnimations();
    _updateAnimations(_screenSize);
  }

  @override
  void dispose() {
    _curvedAnimation?.dispose();
    _curvedAnimationReversed?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.animation,
      builder: (BuildContext context, Widget? child) {
        _lastBounceAnimationValue = _bounceAnimation.value;
        return Transform.scale(
          scale: _scaleTween.evaluate(_bounceAnimation),
          child: Transform.translate(
            offset: switch (widget.phase) {
              _EchoPredictiveBackPhase.commit => _positionAnimation.value,
              _ => _lastDrag = Offset(
                  _positionAnimation.value.dx,
                  _getYShiftPosition(_screenSize.height),
                ),
            },
            child: Opacity(
              opacity: _opacityTween.evaluate(_commitAnimation),
              child: ClipRRect(
                borderRadius: _displayCornerRadii ??
                    BorderRadius.circular(
                      _borderRadiusTween.evaluate(_bounceAnimation),
                    ),
                child: child,
              ),
            ),
          ),
        );
      },
      child: RepaintBoundary(child: widget.child),
    );
  }
}
