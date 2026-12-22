import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/account/account_controller.dart';
import 'package:remote_control_app/account/demo_account.dart';
import 'package:remote_control_app/core/connection_history_store.dart';

void main() {
  test('本地演示账号注销后会话令牌、用户资料、设备列表与本地会话标记被清除', () async {
    final controller = AccountController.instance;
    final demo = DemoAccount.accounts.first;

    await controller.login(
      identifier: demo.username,
      password: demo.password,
      verificationCode: '',
    );

    expect(controller.isLoggedIn, isTrue);
    expect(controller.localSession, isTrue);
    expect(controller.user?.username, demo.username);
    expect(controller.token, startsWith('local-demo-'));

    final result = await controller.deleteAccount();

    // 本地演示账号不写入服务端：服务端删除标记必须为 false，本机清理标记为 true。
    expect(result.serverDeleted, isFalse);
    expect(result.localCleared, isTrue);
    expect(controller.isLoggedIn, isFalse);
    expect(controller.token, isNull);
    expect(controller.user, isNull);
    expect(controller.devices, isEmpty);
    expect(controller.localSession, isFalse);
  });

  test('未登录状态下注销不报错，且不残留会话资料', () async {
    final controller = AccountController.instance;

    final result = await controller.deleteAccount();

    expect(result.serverDeleted, isFalse);
    expect(result.localCleared, isTrue);
    expect(controller.isLoggedIn, isFalse);
    expect(controller.token, isNull);
    expect(controller.user, isNull);
  });

  test('退出登录时清除本地分享记录', () async {
    final historyDir =
        await Directory.systemTemp.createTemp('echotone-logout-history');
    final history = ConnectionHistoryStore.instance
      ..debugDirectory = historyDir;
    final controller = AccountController.instance;
    final demo = DemoAccount.accounts.first;

    await controller.login(
      identifier: demo.username,
      password: demo.password,
      verificationCode: '',
    );
    await history.record(peerName: '待清除设备');
    expect(await history.load(), hasLength(1));

    await controller.logout();

    expect(await history.load(), isEmpty);
    expect(controller.isLoggedIn, isFalse);

    await historyDir.delete(recursive: true);
  });
}
