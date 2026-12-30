import 'dart:convert';
import 'dart:typed_data';

/// 触控/手势动作类型。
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

/// 一条主控发给被控的触控事件；坐标为归一化 0–1 相对坐标。
class ControlEvent {
  ControlEvent({
    required this.action,
    required this.x,
    required this.y,
    required this.timestampMs,
    this.previous,
  });

  final ControlAction action;
  final double x;
  final double y;
  final int timestampMs;
  final ControlPoint? previous;

  factory ControlEvent.fromJson(Map<String, dynamic> json) {
    final prev = json['previous'];
    return ControlEvent(
      action: ControlAction.fromWire(json['action'] as String?),
      x: _clampUnit((json['x'] as num? ?? 0).toDouble()),
      y: _clampUnit((json['y'] as num? ?? 0).toDouble()),
      timestampMs: (json['timestampMs'] as num? ?? 0).toInt(),
      previous: prev is Map<String, dynamic> ? ControlPoint.fromJson(prev) : null,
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
  const ControlPoint({required this.x, required this.y});

  final double x;
  final double y;

  factory ControlPoint.fromJson(Map<String, dynamic> json) => ControlPoint(
        x: ControlEvent._clampUnit((json['x'] as num? ?? 0).toDouble()),
        y: ControlEvent._clampUnit((json['y'] as num? ?? 0).toDouble()),
      );

  Map<String, dynamic> toJson() => <String, dynamic>{'x': x, 'y': y};
}
