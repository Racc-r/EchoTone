import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/core/native_fallback.dart';
import 'package:remote_control_app/main.dart';

void main() {
  testWidgets('设置页展示低版本兼容、悬浮导航栏、连接记录和官方公告入口', (tester) async {
    await tester.pumpWidget(const RemoteControlApp());
    final navigator = NativeFallback.navigatorKey.currentState;
    expect(navigator, isNotNull);
    unawaited(navigator!.pushNamed('/settings'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));

    expect(find.text('低Android版本兼容模式'), findsOneWidget);
    expect(find.text('悬浮导航栏'), findsOneWidget);
    expect(find.text('保留局域网连接记录'), findsOneWidget);
    expect(find.text('官方公告'), findsOneWidget);
    expect(find.text('查看最新官方公告'), findsOneWidget);
    expect(find.text('查看近期更新'), findsOneWidget);
  });
}
