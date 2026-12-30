// Copyright 2014 The Flutter Authors. All rights reserved.
// Use of this source code is governed by a BSD-style license that can be
// found in the LICENSE file.

import 'dart:ui' show clampDouble;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_miuix/miuix.dart';

/// 普通二级页的 HyperOS 横向滑动与视差转场。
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
          child: child,
        ),
      ),
    );
  }
}

/// Android 预测性返回转场：普通进出场沿用 [EchoHyperOsPageTransitionsBuilder]，
/// 手势返回使用共享元素卡片动画，并允许打断仍在进行中的入场动画。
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
    return _PredictiveBackGestureDetector(
      route: route,
      builder: (
        BuildContext context,
        _PredictiveBackPhase phase,
        PredictiveBackEvent? startBackEvent,
        PredictiveBackEvent? currentBackEvent,
      ) {
        if (route.popGestureInProgress) {
          return _PredictiveBackCardTransition(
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

typedef _PredictiveBackWidgetBuilder = Widget Function(
  BuildContext context,
  _PredictiveBackPhase phase,
  PredictiveBackEvent? startBackEvent,
  PredictiveBackEvent? currentBackEvent,
);

enum _PredictiveBackPhase {
  idle,
  start,
  update,
  commit,
  cancel,
}

class _PredictiveBackGestureDetector extends StatefulWidget {
  const _PredictiveBackGestureDetector({
    required this.route,
    required this.builder,
  });

  final _PredictiveBackWidgetBuilder builder;
  final PageRoute<dynamic> route;

  @override
  State<_PredictiveBackGestureDetector> createState() =>
      _PredictiveBackGestureDetectorState();
}

class _PredictiveBackGestureDetectorState
    extends State<_PredictiveBackGestureDetector>
    with WidgetsBindingObserver {
  _PredictiveBackPhase _phase = _PredictiveBackPhase.idle;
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

  void _setPhase(_PredictiveBackPhase phase) {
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
    _setPhase(_PredictiveBackPhase.start);
    _setStartEvent(backEvent);
    _setCurrentEvent(backEvent);
    return true;
  }

  @override
  void handleUpdateBackGestureProgress(PredictiveBackEvent backEvent) {
    _setPhase(_PredictiveBackPhase.update);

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
    _setPhase(_PredictiveBackPhase.cancel);
    widget.route.handleCancelBackGesture();
    _setStartEvent(null);
    _setCurrentEvent(null);
  }

  @override
  void handleCommitBackGesture() {
    _setPhase(_PredictiveBackPhase.commit);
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
        : _PredictiveBackPhase.idle;
    return widget.builder(
      context,
      effectivePhase,
      _startBackEvent,
      _currentBackEvent,
    );
  }
}

/// Android 预测性返回的共享元素卡片转场。
class _PredictiveBackCardTransition extends StatefulWidget {
  const _PredictiveBackCardTransition({
    required this.animation,
    required this.secondaryAnimation,
    required this.phase,
    required this.startBackEvent,
    required this.currentBackEvent,
    required this.child,
  });

  final Animation<double> animation;
  final Animation<double> secondaryAnimation;
  final _PredictiveBackPhase phase;
  final PredictiveBackEvent? startBackEvent;
  final PredictiveBackEvent? currentBackEvent;
  final Widget child;

  @override
  State<_PredictiveBackCardTransition> createState() =>
      _PredictiveBackCardTransitionState();
}

class _PredictiveBackCardTransitionState
    extends State<_PredictiveBackCardTransition>
    with SingleTickerProviderStateMixin {
  static const double _minScale = 0.90;
  static const double _divisionFactor = 20.0;
  static const double _margin = 8.0;
  static const double _yPositionFactor = 0.1;

  static const int _commitMilliseconds = 400;
  static const Curve _curve = Curves.easeInOutCubicEmphasized;
  static const Interval _commitInterval = Interval(
    0.0,
    _commitMilliseconds /
        FadeForwardsPageTransitionsBuilder.kTransitionMilliseconds,
    curve: _curve,
  );

  static const double _deviceBorderRadius = 32.0;

  final Tween<double> _radiusTween =
      Tween<double>(begin: 0.0, end: _deviceBorderRadius);
  final Tween<double> _fadeTween = Tween<double>(begin: 1.0, end: 0.0);
  final Tween<double> _scaleTween = Tween<double>(begin: 1.0, end: _minScale);

  final ProxyAnimation _commitAnim = ProxyAnimation();
  final ProxyAnimation _bounceAnim = ProxyAnimation();
  double _lastBounceValue = 0.0;
  final ProxyAnimation _animation = ProxyAnimation();

  CurvedAnimation? _forwardCurve;
  CurvedAnimation? _reversedCurve;
  late Animation<Offset> _positionAnim;
  Offset _lastOffset = Offset.zero;

  double _yShift(double screenHeight) {
    final double startTouchY = widget.startBackEvent?.touchOffset?.dy ?? 0;
    final double currentTouchY = widget.currentBackEvent?.touchOffset?.dy ?? 0;
    final double rawYShift = currentTouchY - startTouchY;
    final double easedYShift = Curves.easeOut.transform(
          clampDouble(rawYShift.abs() / screenHeight, 0.0, 1.0),
        ) *
        rawYShift.sign *
        (screenHeight / _divisionFactor - _margin);

    return clampDouble(easedYShift, -screenHeight / 10, screenHeight / 10);
  }

  void _syncAnimations(Size screenSize) {
    _animation.parent = switch (widget.phase) {
      _PredictiveBackPhase.commit => _reversedCurve,
      _ => widget.animation,
    };

    _bounceAnim.parent = switch (widget.phase) {
      _PredictiveBackPhase.commit => Tween<double>(
          begin: 0.0,
          end: _lastBounceValue,
        ).animate(_forwardCurve!),
      _ => ReverseAnimation(widget.animation),
    };

    _commitAnim.parent = switch (widget.phase) {
      _PredictiveBackPhase.commit => _animation,
      _ => kAlwaysDismissedAnimation,
    };

    final double xShift = screenSize.width / _divisionFactor - _margin;
    _positionAnim = _animation.drive(switch (widget.phase) {
      _PredictiveBackPhase.commit => Tween<Offset>(
          begin: _lastOffset,
          end: Offset(screenSize.height * _yPositionFactor, 0.0),
        ),
      _ => Tween<Offset>(
          begin: switch (widget.currentBackEvent?.swipeEdge) {
            SwipeEdge.left =>
              Offset(xShift, _yShift(screenSize.height)),
            SwipeEdge.right =>
              Offset(-xShift, _yShift(screenSize.height)),
            null => Offset(xShift, _yShift(screenSize.height)),
          },
          end: Offset.zero,
        ),
    });
  }

  void _syncCurvedAnimations() {
    _forwardCurve?.dispose();
    _reversedCurve?.dispose();
    _forwardCurve =
        CurvedAnimation(parent: widget.animation, curve: _commitInterval);
    _reversedCurve = CurvedAnimation(
      parent: ReverseAnimation(widget.animation),
      curve: _commitInterval,
    );
  }

  @override
  void didUpdateWidget(
    _PredictiveBackCardTransition oldWidget,
  ) {
    super.didUpdateWidget(oldWidget);

    if (widget.animation != oldWidget.animation) {
      _syncCurvedAnimations();
    }
    if (widget.phase != oldWidget.phase &&
        widget.phase == _PredictiveBackPhase.commit) {
      _syncAnimations(MediaQuery.sizeOf(context));
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncCurvedAnimations();
    _syncAnimations(MediaQuery.sizeOf(context));
  }

  @override
  void dispose() {
    _forwardCurve?.dispose();
    _reversedCurve?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.animation,
      builder: (BuildContext context, Widget? child) {
        _lastBounceValue = _bounceAnim.value;
        return Transform.scale(
          scale: _scaleTween.evaluate(_bounceAnim),
          child: Transform.translate(
            offset: switch (widget.phase) {
              _PredictiveBackPhase.commit => _positionAnim.value,
              _ => _lastOffset = Offset(
                  _positionAnim.value.dx,
                  _yShift(MediaQuery.heightOf(context)),
                ),
            },
            child: Opacity(
              opacity: _fadeTween.evaluate(_commitAnim),
              child: ClipRRect(
                borderRadius: MediaQuery.displayCornerRadiiOf(context) ??
                    BorderRadius.circular(
                      _radiusTween.evaluate(_bounceAnim),
                    ),
                child: child,
              ),
            ),
          ),
        );
      },
      child: widget.child,
    );
  }
}
