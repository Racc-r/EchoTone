import 'dart:convert';
import 'dart:typed_data';

/// 触控/手势动作类型。
///
/// 与 Android `MotionEvent` 常见动作对齐：按下、抬起、移动；
/// 额外保留点击（DOWN 后紧跟 UP 的简化事件）与滑动结束，便于界面层一次表达。
enum ControlAction {
  down,
  up,
  move,
  tap,
  cancel;

  static ControlAction fromWire(String? name) => switch (name) {
        'down' => ControlAction.down,
        'up' => ControlAction.up,
        'move' => ControlAction.move,
        'tap' => ControlAction.tap,
        'cancel' => ControlAction.cancel,
        _ => ControlAction.down,
      };

  String get wireName => switch (this) {
        ControlAction.down => 'down',
        ControlAction.up => 'up',
        ControlAction.move => 'move',
        ControlAction.tap => 'tap',
        ControlAction.cancel => 'cancel',
      };
}

/// 一条主控发给被控的触控事件。
///
/// 坐标使用归一化 0–1 相对坐标：`x`、`y` 为触点在投屏预览中的比例位置；
/// 被控端收到后乘以本机屏幕宽高换算为像素。预览与真机分辨率、方向不一致时，
/// 横竖屏与旋转适配在真机阶段单独校正。
class ControlEvent {
  final ControlAction action;

  /// 归一化横坐标，范围 0–1。
  final double x;

  /// 归一化纵坐标，范围 0–1。
  final double y;

  /// 事件时间戳（毫秒），由主控端生成，仅用于排序与延迟估算。
  final int timestampMs;

  /// 滑动事件的上一触点归一化坐标；非 move 事件为 `null`。
  final ControlPoint? previous;

  ControlEvent({
    required this.action,
    required this.x,
    required this.y,
    required this.timestampMs,
    this.previous,
  });

  factory ControlEvent.fromJson(Map<String, dynamic> json) {
    final prev = json['previous'];
    return ControlEvent(
      action: ControlAction.fromWire(json['action'] as String?),
      x: _clampUnit((json['x'] as num? ?? 0).toDouble()),
      y: _clampUnit((json['y'] as num? ?? 0).toDouble()),
      timestampMs: (json['timestampMs'] as num? ?? 0).toInt(),
      previous: prev is Map<String, dynamic>
          ? ControlPoint.fromJson(prev)
          : null,
    );
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'type': 'control',
        'action': action.wireName,
        'x': _clampUnit(x),
        'y': _clampUnit(y),
        'timestampMs': timestampMs,
        if (previous != null) 'previous': previous!.toJson(),
      };

  Uint8List encodeHeader() => utf8.encode('${jsonEncode(toJson())}\n');

  static ControlEvent decodeHeader(Map<String, dynamic> header) =>
      ControlEvent.fromJson(header);

  static double _clampUnit(double value) => value.clamp(0, 1).toDouble();
}

/// 归一化触点坐标，用于表达滑动路径上的前后两点。
class ControlPoint {
  final double x;
  final double y;

  const ControlPoint({required this.x, required this.y});

  factory ControlPoint.fromJson(Map<String, dynamic> json) => ControlPoint(
        x: ControlEvent._clampUnit((json['x'] as num? ?? 0).toDouble()),
        y: ControlEvent._clampUnit((json['y'] as num? ?? 0).toDouble()),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{'x': x, 'y': y};
}
