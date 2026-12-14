import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/main.dart';

void main() {
  testWidgets('玻璃分段控件可以切换主控端与被控端', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const RemoteControlApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('作为主控端，连接对端'), findsOneWidget);
    expect(find.text('生成验证码'), findsNothing);

    await tester.tap(find.text('被控端'));
    await tester.pump();
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(milliseconds: 120));
    expect(tester.takeException(), isNull);

    await tester.pump(const Duration(milliseconds: 240));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('生成验证码'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
