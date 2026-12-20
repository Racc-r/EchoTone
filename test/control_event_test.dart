import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/remote/control_event.dart';

void main() {
  test('事件序列化为控制帧并可还原，坐标被限制在 0–1', () {
    final event = ControlEvent(
      action: ControlAction.move,
      x: 1.4,
      y: -0.3,
      timestampMs: 1700000000123,
      previous: const ControlPoint(x: 0.2, y: 0.3),
    );

    final header = event.toJson();
    expect(header['type'], 'control');
    expect(header['action'], 'move');
    expect(header['x'], 1.0);
    expect(header['y'], 0.0);
    expect(header['previous'], isNotNull);

    final restored = ControlEvent.fromJson(header);
    expect(restored.action, ControlAction.move);
    expect(restored.x, closeTo(1.0, 1e-9));
    expect(restored.y, closeTo(0.0, 1e-9));
    expect(restored.timestampMs, 1700000000123);
    expect(restored.previous?.x, closeTo(0.2, 1e-9));
    expect(restored.previous?.y, closeTo(0.3, 1e-9));
  });

  test('编码头为换行结尾的 UTF-8 JSON，无二进制载荷', () {
    final event = ControlEvent(
      action: ControlAction.tap,
      x: 0.5,
      y: 0.25,
      timestampMs: 1,
    );
    final bytes = event.encodeHeader();
    expect(bytes.last, 10);
    final header = jsonDecode(utf8.decode(bytes.sublist(0, bytes.length - 1)))
        as Map<String, dynamic>;
    final decoded = ControlEvent.decodeHeader(header);
    expect(decoded.action, ControlAction.tap);
  });

  test('未知动作回退为 down，缺失字段使用安全默认值', () {
    final event = ControlEvent.fromJson(const <String, dynamic>{
      'action': 'unknown',
    });
    expect(event.action, ControlAction.down);
    expect(event.x, 0.0);
    expect(event.y, 0.0);
    expect(event.previous, isNull);
  });
}
