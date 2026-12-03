import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/network/lan_endpoint.dart';
import 'package:remote_control_app/network/share_message.dart';
import 'package:remote_control_app/network/share_session.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('关闭本机分享后恢复初始状态', () async {
    final session = ShareSession();
    session.messages.add(
      ShareMessage(
        id: '1',
        mine: true,
        time: DateTime.now(),
        type: 'text',
        text: '测试消息',
      ),
    );

    await session.stopHost();

    expect(session.isActive, isFalse);
    expect(session.peers, isEmpty);
    expect(session.messages, isEmpty);
    expect(session.status, '尚未开启分享');
  });

  test('设备页本机端点仍按主机地址或设备标识识别并隐藏', () {
    final session = ShareSession();
    session.localEndpoint = LanEndpoint(
      host: '192.168.1.10',
      port: 47831,
      deviceId: 'device-1',
      isLocal: true,
    );

    final sameHost = LanEndpoint(
      host: '192.168.1.10',
      port: 47832,
      deviceId: 'other-device',
    );
    final sameDeviceId = LanEndpoint(
      host: '192.168.1.11',
      port: 47832,
      deviceId: 'device-1',
    );
    final other = LanEndpoint(
      host: '192.168.1.12',
      port: 47832,
      deviceId: 'other-device',
    );

    expect(session.isSelfEndpoint(sameHost), isTrue);
    expect(session.isSelfEndpoint(sameDeviceId), isTrue);
    expect(session.isSelfEndpoint(other), isFalse);
  });

  test('对端广播中的本机标记不会覆盖其远程端点身份', () {
    final remote = LanEndpoint.fromMap(const {
      'host': '192.168.1.12',
      'port': 47832,
      'pairingCode': '123456',
      'isLocal': true,
    });

    expect(remote.isLocal, isFalse);
    expect(remote.pairingCode, '123456');
  });

  test('主控端连接前只通过验证码拒绝本机端点', () async {
    final session = ShareSession();
    session.localEndpoint = LanEndpoint(
      host: '127.0.0.1',
      port: 47831,
      pairingCode: '123456',
      deviceId: 'local-device',
      isLocal: true,
    );
    final selfPeer = LanEndpoint(
      host: '192.168.1.12',
      port: 47831,
      pairingCode: '123456',
      deviceId: 'remote-device',
    );

    expect(session.hasSamePairingCode(selfPeer), isTrue);
    expect(() => session.connect(selfPeer), throwsStateError);
  });

  test('握手响应可复现，并随随机数变化', () {
    const code = '123456';
    final same = ShareSession.authResponse(code, 'nonce-a');
    final repeated = ShareSession.authResponse(code, 'nonce-a');
    final differentNonce = ShareSession.authResponse(code, 'nonce-b');

    expect(same, repeated);
    expect(same, isNot(differentNonce));
  });

  test('文件消息进度可更新且原消息保持不变', () {
    final message = ShareMessage(
      id: 'file-1',
      mine: true,
      time: DateTime.now(),
      type: 'file',
      fileSize: 10,
      progress: 0,
    );

    final updated = message.copyWith(progress: 0.5);
    expect(updated.progress, closeTo(0.5, 1e-9));
    expect(message.progress, 0);
  });
}
