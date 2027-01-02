import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/main.dart';

void main() {
  testWidgets('wide landscape rail sits below top bar and switches tabs', (tester) async {
    tester.view.physicalSize = const Size(3200, 2136);
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const RemoteControlApp());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    final topBar = tester.getRect(find.byType(MiuixGlassTopAppBar));
    final rail = tester.getRect(find.byType(MiuixNavigationRail));
    expect(rail.top, greaterThanOrEqualTo(topBar.bottom - 1));

    final railItems = find.byType(MiuixNavigationRailItem);
    expect(railItems, findsNWidgets(3));

    await tester.tap(railItems.at(1));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('局域网聊天与文件传输'), findsWidgets);

    await tester.tap(railItems.at(0));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('验证码配对'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
