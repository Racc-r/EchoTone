import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';

import '../core/platform_compatibility.dart';

/// 按 Compose 的 NestedScrollConnection 语义折叠首页顶栏：
/// 上滑时先消费位移让大标题折叠，折叠完才滚动内容；下滑时如果在内容顶部，
/// 先把折叠的标题展开。内容不足一屏时不再强制滚动内容，也不会出现白底遮罩。
class EchoTopBarScrollPhysics extends BouncingScrollPhysics {
  const EchoTopBarScrollPhysics({
    required this.topBarState,
    this.onUserOffset,
    super.parent,
  });

  final MiuixTopAppBarState topBarState;
  final VoidCallback? onUserOffset;

  ClampingScrollPhysics get _clamping => ClampingScrollPhysics(parent: parent);

  @override
  EchoTopBarScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return EchoTopBarScrollPhysics(
      topBarState: topBarState,
      onUserOffset: onUserOffset,
      parent: buildParent(ancestor),
    );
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

  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) => true;

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    onUserOffset?.call();
    final limit = topBarState.heightOffsetLimit;
    if (!limit.isFinite) {
      return super.applyPhysicsToUserOffset(position, offset);
    }
    final current = topBarState.heightOffset;
    var remaining = offset;
    if (remaining < 0) {
      // 上滑：顶栏优先折叠，标题折叠完才把余量交给内容。
      if (current > limit) {
        final next = (current + remaining).clamp(limit, 0.0).toDouble();
        topBarState.heightOffset = next;
        remaining -= next - current;
      }
    } else if (remaining > 0) {
      // 下滑：只有内容在顶部时，才优先把已折叠的标题展开。
      final atTop = position.pixels <= position.minScrollExtent + 0.5;
      if (current < 0 && atTop) {
        final next = (current + remaining).clamp(limit, 0.0).toDouble();
        topBarState.heightOffset = next;
        remaining -= next - current;
      }
    }
    if (remaining.abs() < 0.001) return 0.0;
    // 短页面没有可滚动内容时丢弃余量，避免内容被强制滚动。
    if (position.maxScrollExtent <= position.minScrollExtent + 0.5) {
      return 0.0;
    }
    if (PlatformCompatibility.instance.legacyUi) {
      return _clamping.applyPhysicsToUserOffset(position, remaining);
    }
    return super.applyPhysicsToUserOffset(position, remaining);
  }
}
