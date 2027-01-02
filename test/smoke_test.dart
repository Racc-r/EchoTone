import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/core/platform_compatibility.dart';
import 'package:remote_control_app/core/native_fallback.dart';
import 'package:remote_control_app/main.dart';
import 'package:remote_control_app/network/share_session.dart';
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

  testWidgets('Windows设备连接二级页可切换局域网连接与手动连接', (tester) async {
    await tester.pumpWidget(const RemoteControlApp());
    final session = ShareSession();
    final navigator = NativeFallback.navigatorKey.currentState;
    expect(navigator, isNotNull);
    unawaited(
      navigator!.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'WindowsConnectPageTest'),
          builder: (_) => WindowsConnectPage(session: session),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 600));

    expect(find.text('Windows设备连接'), findsOneWidget);
    expect(find.text('局域网连接'), findsOneWidget);
    expect(find.text('手动连接'), findsOneWidget);
    expect(find.text('等待发现局域网设备…'), findsOneWidget);
    expect(
      find.textContaining('若无法发现Windows设备则需切换至手动连接'),
      findsOneWidget,
    );

    await tester.tap(find.text('手动连接'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('手动连接Windows设备'), findsOneWidget);
    expect(
      find.textContaining('若无法发现Windows设备，请填写对应设备的「IP:端口」进行连接。'),
      findsOneWidget,
    );
    expect(find.text('连接设备'), findsOneWidget);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is MiuixTextField && widget.label == '默认分享端口47831',
      ),
      findsOneWidget,
    );

    navigator.pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    session.dispose();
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

  testWidgets('局域网权限说明弹窗文案与按钮正确', (tester) async {
    await tester.pumpWidget(const RemoteControlApp());
    // 首次进入/自动请求路径不应弹说明弹窗。
    expect(find.text('局域网权限说明'), findsNothing);
    final context = tester.element(find.byType(Navigator).first);
    unawaited(showLanPermissionExplanationDialog(context));
    await tester.pump();

    expect(find.text('局域网权限说明'), findsOneWidget);
    expect(find.text(lanPermissionExplanationMessage), findsOneWidget);
    expect(find.text('取消'), findsOneWidget);
    expect(find.text('开始授权'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pump();
  });

  testWidgets('底栏长按来回拖动和松手选中断续正常', (tester) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const RemoteControlApp());
    final barFinder = find.byType(EchoGlassNavigationBar);
    expect(barFinder, findsOneWidget);
    Finder itemLabel(String label) => find.descendant(
      of: barFinder,
      matching: find.text(label),
    );
    final start = tester.getCenter(itemLabel('控制'));
    final profile = tester.getCenter(itemLabel('我的'));
    final share = tester.getCenter(itemLabel('分享'));

    final gesture = await tester.startGesture(start);
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveTo(Offset(profile.dx, start.dy));
    await tester.pump(const Duration(milliseconds: 16));
    await gesture.moveTo(Offset(share.dx, start.dy));
    await tester.pump(const Duration(milliseconds: 120));
    await gesture.up();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 700));

    expect(tester.widget<EchoGlassNavigationBar>(barFinder).selectedIndex, 1);
  });


  testWidgets('我的页分组设置行按压高亮按卡片圆角裁剪', (tester) async {
    await tester.pumpWidget(const RemoteControlApp());
    final rail = find.byType(MiuixNavigationRail);
    if (rail.evaluate().isNotEmpty) {
      await tester.tap(
        find.descendant(of: rail, matching: find.text('我的')),
      );
    } else {
      await tester.tap(
        find.descendant(
          of: find.byType(EchoGlassNavigationBar),
          matching: find.text('我的'),
        ),
      );
    }
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final clip = find.ancestor(
      of: find.text('连接记录'),
      matching: find.byWidgetPredicate(
        (widget) =>
            widget is ClipPath &&
            widget.clipper is ShapeBorderClipper &&
            (widget.clipper as ShapeBorderClipper).shape
                is MiuixSquircleBorder,
      ),
    );
    expect(clip, findsOneWidget);
  });

  testWidgets('控制页可在验证码配对与手动配对之间切换', (tester) async {
    await tester.pumpWidget(const RemoteControlApp());
    expect(find.text('验证码配对'), findsOneWidget);
    expect(find.text('可切换手动配对'), findsOneWidget);
    expect(
      find.textContaining('需获取网络及定位权限才可使用'),
      findsNothing,
    );
    await tester.tap(find.text('可切换手动配对'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 800));

    expect(find.text('手动配对'), findsOneWidget);
    expect(find.text('可切换验证码配对'), findsOneWidget);
    expect(find.text('手动连接Windows设备'), findsNothing);
    expect(
      find.byWidgetPredicate(
        (widget) =>
            widget is MiuixTextField && widget.label == '默认控制端口47821',
      ),
      findsOneWidget,
    );
    expect(find.byIcon(Icons.computer), findsWidgets);
  });
}
