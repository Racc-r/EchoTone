import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/main.dart';

void main() {
  testWidgets('应用首页可正常构建', (tester) async {
    await tester.pumpWidget(const RemoteControlApp());
    expect(find.text('分享'), findsOneWidget);
    expect(find.text('控制设备（暂不支持）'), findsOneWidget);
    expect(find.text('开发中版本，可能有异常问题，请及时反馈'), findsOneWidget);
  });

  testWidgets('浅色与深色模式可正常构建', (tester) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(platformBrightness: Brightness.light),
        child: const RemoteControlApp(),
      ),
    );
    expect(find.text('分享'), findsOneWidget);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(platformBrightness: Brightness.dark),
        child: const RemoteControlApp(),
      ),
    );
    expect(find.text('分享'), findsOneWidget);
  });
}
