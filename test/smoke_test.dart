import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/main.dart';
import 'package:remote_control_app/ui/echo_layout.dart';

void main() {
  testWidgets('平板横屏使用侧边导航，手机竖屏保留底部导航', (tester) async {
    // 默认测试视口为 800×600 横屏，应切换为侧边导航栏。
    await tester.pumpWidget(const RemoteControlApp());
    expect(find.text('分享'), findsOneWidget);
    expect(find.text('控制设备（暂不支持）'), findsOneWidget);
    expect(find.text('我的'), findsOneWidget);
    expect(find.text('开发中版本，可能有异常问题，请及时反馈'), findsNothing);

    // 切换为竖屏窄窗口后，保留原有底部导航与开发提示。
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const RemoteControlApp());
    expect(find.text('分享'), findsOneWidget);
    expect(find.text('开发中版本，可能有异常问题，请及时反馈'), findsOneWidget);
    expect(find.byType(MiuixNavigationBar), findsOneWidget);
  });

  testWidgets('横屏窄高度切换侧边标签不发生底部溢出', (tester) async {
    tester.view.physicalSize = const Size(720, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const RemoteControlApp());
    expect(find.byType(MiuixNavigationRail), findsOneWidget);

    for (final label in ['分享', '我的', '控制']) {
      await tester.tap(
        find.descendant(
          of: find.byType(MiuixNavigationRail),
          matching: find.text(label),
        ),
      );
      await tester.pump();
    }
  });

  testWidgets('消息输入栏按输入法 inset 跟随上移', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(
            viewInsets: EdgeInsets.only(bottom: 240),
          ),
          child: EchoKeyboardInsetPadding(
            child: SizedBox(height: 48),
          ),
        ),
      ),
    );

    final padding = tester.widget<Padding>(
      find
          .descendant(
            of: find.byType(EchoKeyboardInsetPadding),
            matching: find.byType(Padding),
          )
          .first,
    );
    expect(padding.padding, const EdgeInsets.only(bottom: 240));
  });

  testWidgets('浅色与深色模式可正常构建', (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(platformBrightness: Brightness.light),
        child: RemoteControlApp(),
      ),
    );
    expect(find.text('分享'), findsOneWidget);

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(platformBrightness: Brightness.dark),
        child: RemoteControlApp(),
      ),
    );
    expect(find.text('分享'), findsOneWidget);
  });

  testWidgets('页面文本均关闭下划线装饰', (tester) async {
    await tester.pumpWidget(const RemoteControlApp());

    for (final element in find.byType(Text).evaluate()) {
      final text = element.widget as Text;
      final decoration = text.style?.decoration;
      expect(decoration == null || identical(decoration, TextDecoration.none),
          isTrue);
    }
  });
}
