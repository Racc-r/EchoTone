import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/core/platform_compatibility.dart';
import 'package:remote_control_app/main.dart';
import 'package:remote_control_app/ui/echo_layout.dart';
import 'package:remote_control_app/ui/echo_ui.dart';
import 'package:remote_control_app/widgets/echo_glass_navigation_bar.dart';

void main() {
  test('Windows 设备使用电脑图标，其他设备保持手机图标', () {
    expect(echoDeviceIcon(isWindows: true), Icons.computer);
    expect(echoDeviceIcon(isWindows: false), Icons.phone_iphone);
  });

  test('Android 15 为 Material 降级边界，API 34 降级、API 35 保留当前界面', () {
    expect(useLegacyMaterialUi(34), isTrue);
    expect(useLegacyMaterialUi(35), isFalse);
  });

  testWidgets('平板横屏使用侧边导航，手机竖屏保留悬浮底部导航', (tester) async {
    // 默认测试视口为 800×600 横屏，应切换为侧边导航栏。
    await tester.pumpWidget(const RemoteControlApp());
    expect(find.text('控制设备'), findsOneWidget);
    expect(find.text('开发中版本，可能有异常问题，请及时反馈'), findsNothing);

    // 切换为竖屏窄窗口后，保留原有 Glass 悬浮底部导航。
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const RemoteControlApp());
    expect(find.text('开发中版本，可能有异常问题，请及时反馈'), findsNothing);
    expect(find.byType(EchoGlassNavigationBar), findsOneWidget);

    final portraitControlTitle = find.text('控制设备');
    expect(
      find.ancestor(
        of: portraitControlTitle,
        matching: find.byType(SingleChildScrollView),
      ),
      findsNothing,
    );
  });

  testWidgets('横屏窄高度切换侧边标签不发生底部溢出', (tester) async {
    tester.view.physicalSize = const Size(720, 320);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const RemoteControlApp());
    expect(find.byType(MiuixNavigationRail), findsOneWidget);

    final landscapeControlTitle = find.text('控制设备');
    expect(
      find.ancestor(
        of: landscapeControlTitle,
        matching: find.byType(MiuixGlassTopAppBar),
      ),
      findsOneWidget,
    );

    for (final label in ['分享', '我的', '控制']) {
      await tester.tap(
        find.descendant(
          of: find.byType(MiuixNavigationRail),
          matching: find.text(label),
        ),
      );
      await tester.pump();

      if (label == '我的') {
        expect(
          find.ancestor(
            of: find.text('赞赏'),
            matching: find.byType(ListView),
          ),
          findsOneWidget,
        );
      }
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
    expect(find.text('控制设备'), findsOneWidget);

    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(platformBrightness: Brightness.dark),
        child: RemoteControlApp(),
      ),
    );
    expect(find.text('控制设备'), findsOneWidget);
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

  testWidgets('控制页提供 Windows设备手动连接入口和电脑图标', (tester) async {
    await tester.pumpWidget(const RemoteControlApp());
    final fields = tester
        .widgetList<MiuixTextField>(find.byType(MiuixTextField))
        .map((field) => field.label)
        .toList();
    expect(fields, contains('手动连接 Windows设备（IP[:端口]）'));
    expect(fields, contains('输入对端 6 位验证码'));
    expect(find.byIcon(Icons.computer), findsWidgets);
  });
}
