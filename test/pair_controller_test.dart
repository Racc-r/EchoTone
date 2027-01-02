import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/pair/pair_controller.dart';

void main() {
  test('未连接时再次生成受 15 分钟冷却约束', () {
    final pair = PairController();
    expect(pair.startHost().ok, isTrue);
    expect(pair.startHost().ok, isFalse);
  });

  test('连接结束导致失效后，再次生成冷却为 2 分钟', () {
    var now = DateTime(2026, 12, 3, 12, 0);
    final pair = PairController(clock: () => now);
    expect(pair.startHost().ok, isTrue);

    pair.markConnectionClosed();
    expect(pair.codeExpired, isTrue);
    expect(pair.activeCode, isNull);
    expect(pair.startHost().ok, isFalse);
    expect(pair.refreshLockDescription, '2 分钟内');

    now = now.add(const Duration(minutes: 2, seconds: 1));
    expect(pair.isRefreshLocked, isFalse);
    expect(pair.refreshLockDescription, '已可重新生成');
    expect(pair.startHost().ok, isTrue);
  });

  test('生成后验证码对外可见；未生成前保持遮罩状态', () {
    final pair = PairController();
    expect(pair.activeCode, isNull);

    final result = pair.startHost();
    expect(result.ok, isTrue);
    expect(pair.activeCode, result.code);
  });

  test('连接结束后在有效期内保留可用于重连的旧验证码', () {
    var now = DateTime(2026, 12, 3, 12, 0);
    final pair = PairController(clock: () => now);
    final result = pair.startHost();
    final code = result.code!;
    pair.markConnectionClosed();
    expect(pair.reconnectCode, code);
    now = now.add(PairController.validWindow + const Duration(seconds: 1));
    expect(pair.reconnectCode, isNull);
  });

  test('本机失效状态不会导致对端验证码被误判过期', () {
    final pair = PairController();
    pair.startHost();
    pair.markConnectionClosed();

    pair.acceptPeerCode('123456');
    expect(pair.verifyCode('123456'), PairVerdict.ok);
    expect(pair.verifyCode('654321'), PairVerdict.mismatch);
  });

  test('清除旧 peer code 后手动连接不会复用上一台设备的验证码', () {
    final pair = PairController();
    pair.acceptPeerCode('123456');
    expect(pair.verifyCode('123456'), PairVerdict.ok);

    pair.clearPeerCode();
    expect(pair.hasPeerCode, isFalse);
    expect(pair.verifyCode('123456'), PairVerdict.missingPeer);
  });
}
