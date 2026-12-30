import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/core/back_gesture_settings.dart';
import 'package:remote_control_app/core/back_gesture_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const backGestureChannel =
      MethodChannel('com.qikexing.echotone/back_gesture');

  late Directory tempDirectory;
  late BackGestureStore store;
  late Map<String, Object?> navigationResult;
  final platformCalls = <MethodCall>[];

  setUp(() async {
    tempDirectory = await Directory.systemTemp.createTemp(
      'echotone-back-gesture',
    );
    store = BackGestureStore()..debugDirectory = tempDirectory;
    navigationResult = const {
      'navigationMode': 2,
      'gestureNavigation': true,
      'sdkInt': 34,
    };

    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(backGestureChannel, (call) async {
      if (call.method == 'getNavigationMode') return navigationResult;
      return null;
    });
    messenger.setMockMethodCallHandler(SystemChannels.platform, (
      call,
    ) async {
      platformCalls.add(call);
      return null;
    });
  });

  tearDown(() async {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(backGestureChannel, null);
    messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    platformCalls.clear();
    await tempDirectory.delete(recursive: true);
  });

  Future<void> writeSavedEnabled(bool enabled) async {
    await File('${tempDirectory.path}/back_gesture_state.json').writeAsString(
      jsonEncode({'predictiveBackEnabled': enabled}),
    );
  }

  BackGestureSettings createSettings() {
    return BackGestureSettings.test(store: store)..debugIsAndroid = true;
  }

  test('全面屏手势且系统支持时显示开关，并恢复用户开启状态', () async {
    await writeSavedEnabled(true);
    final settings = createSettings();

    await settings.initialize();

    expect(settings.showSwitch, isTrue);
    expect(settings.isGestureNavigation, isTrue);
    expect(settings.isPredictiveBackSupported, isTrue);
    expect(settings.enabled, isTrue);
    expect(settings.isEnabled, isTrue);
    expect(
      platformCalls.where(
        (call) =>
            call.method == 'SystemNavigator.setFrameworkHandlesBack' &&
            call.arguments == false,
      ),
      isEmpty,
    );
  });

  test('三键导航隐藏开关，并强制关闭和持久化', () async {
    await writeSavedEnabled(true);
    navigationResult = const {
      'navigationMode': 0,
      'gestureNavigation': false,
      'sdkInt': 34,
    };
    final settings = createSettings();

    await settings.initialize();

    expect(settings.showSwitch, isFalse);
    expect(settings.isGestureNavigation, isFalse);
    expect(settings.enabled, isFalse);
    expect(settings.isEnabled, isFalse);
    expect(platformCalls.last.arguments, isTrue);

    final raw = await File(
      '${tempDirectory.path}/back_gesture_state.json',
    ).readAsString();
    expect(jsonDecode(raw)['predictiveBackEnabled'], isFalse);
  });

  test('Android 13 以下不显示开关，即使手势导航也不启用', () async {
    navigationResult = const {
      'navigationMode': 2,
      'gestureNavigation': true,
      'sdkInt': 32,
    };
    final settings = createSettings();

    await settings.initialize();

    expect(settings.showSwitch, isFalse);
    expect(settings.isPredictiveBackSupported, isFalse);
    expect(settings.isEnabled, isFalse);
    expect(platformCalls.last.arguments, isTrue);
  });

  test('用户打开和关闭时同步 Flutter 返回接管状态', () async {
    final settings = createSettings();
    await settings.initialize();

    expect(settings.enabled, isFalse);
    expect(platformCalls.last.arguments, isTrue);

    await settings.setEnabled(true);
    expect(settings.enabled, isTrue);
    expect(settings.isEnabled, isTrue);
    expect(
      platformCalls.where(
        (call) =>
            call.method == 'SystemNavigator.setFrameworkHandlesBack' &&
            call.arguments == false,
      ),
      isEmpty,
    );

    await settings.setEnabled(false);
    expect(settings.enabled, isFalse);
    expect(settings.isEnabled, isFalse);
    expect(platformCalls.last.arguments, isTrue);
  });

  test('非手势导航下尝试打开不会生效', () async {
    navigationResult = const {
      'navigationMode': 0,
      'gestureNavigation': false,
      'sdkInt': 34,
    };
    final settings = createSettings();
    await settings.initialize();

    await settings.setEnabled(true);

    expect(settings.enabled, isFalse);
    expect(settings.isEnabled, isFalse);
  });

  test('状态文件损坏时按默认关闭处理', () async {
    await File('${tempDirectory.path}/back_gesture_state.json').writeAsString(
      '{broken-json',
    );
    final settings = createSettings();

    await settings.initialize();

    expect(settings.enabled, isFalse);
    expect(settings.isEnabled, isFalse);
  });
}
