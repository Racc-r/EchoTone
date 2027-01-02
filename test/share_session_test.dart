import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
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

  test('后台期间断开不立即重连，回到前台后才尝试', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final session = ShareSession();
    await session.connect(
      LanEndpoint(
        host: InternetAddress.loopbackIPv4.address,
        port: server.port,
      ),
      autoReconnect: true,
    );

    session.didChangeAppLifecycleState(AppLifecycleState.paused);
    await server.close();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(session.isReconnecting, isFalse);

    session.didChangeAppLifecycleState(AppLifecycleState.resumed);
    session.reconnectNow();
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(session.isReconnecting, isTrue);

    session.dispose();
  });

  test('进程进入 detached 或手动关闭后，回前台也不重连', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final detachedSession = ShareSession();
    await detachedSession.connect(
      LanEndpoint(
        host: InternetAddress.loopbackIPv4.address,
        port: server.port,
      ),
      autoReconnect: true,
    );
    detachedSession.didChangeAppLifecycleState(AppLifecycleState.paused);
    detachedSession.didChangeAppLifecycleState(AppLifecycleState.detached);
    detachedSession.reconnectNow();
    expect(detachedSession.isReconnecting, isFalse);
    detachedSession.dispose();

    final manualServer =
        await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final manualSession = ShareSession();
    await manualSession.connect(
      LanEndpoint(
        host: InternetAddress.loopbackIPv4.address,
        port: manualServer.port,
      ),
      autoReconnect: true,
    );
    await manualSession.stopHost();
    manualSession.didChangeAppLifecycleState(AppLifecycleState.paused);
    manualSession.didChangeAppLifecycleState(AppLifecycleState.resumed);
    manualSession.reconnectNow();
    expect(manualSession.isReconnecting, isFalse);
    manualSession.dispose();
    await manualServer.close();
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

  test('分享连接前按 IP 或设备标识拒绝本机端点，不使用验证码', () async {
    final session = ShareSession();
    session.localEndpoint = LanEndpoint(
      host: '192.168.1.10',
      port: 47831,
      deviceId: 'local-device',
      isLocal: true,
    );
    final selfPeer = LanEndpoint(
      host: '192.168.1.10',
      port: 47832,
      deviceId: 'remote-device',
    );
    final otherPeer = LanEndpoint(
      host: '192.168.1.12',
      port: 47832,
      deviceId: 'remote-device',
    );

    expect(session.isSelfPeer(selfPeer), isTrue);
    expect(session.isSelfPeer(otherPeer), isFalse);
    expect(() => session.connect(selfPeer), throwsStateError);
  });

  test('投屏通道意外断开后不自动重连', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((socket) => socket.close());

    final session = ShareSession();
    await session.connect(
      LanEndpoint(
          host: InternetAddress.loopbackIPv4.address, port: server.port),
      autoReconnect: false,
    );
    expect(session.isConnected, isTrue);

    await Future<void>.delayed(const Duration(milliseconds: 100));

    expect(session.isConnected, isFalse);
    expect(session.isReconnecting, isFalse);

    await server.close();
    session.dispose();
  });

  test('广播超时的局域网设备会从可连接列表移除', () {
    final session = ShareSession();
    final stale = LanEndpoint(
      host: '192.168.1.20',
      port: 47831,
      deviceId: 'stale-device',
    );
    final fresh = LanEndpoint(
      host: '192.168.1.21',
      port: 47831,
      deviceId: 'fresh-device',
    );
    session.peers.addAll([stale, fresh]);
    session.debugMarkPeerSeen(
      stale,
      DateTime.now().subtract(const Duration(seconds: 7)),
    );
    session.debugMarkPeerSeen(fresh, DateTime.now());

    session.debugPruneStalePeers();

    expect(session.peers.map((peer) => peer.host), ['192.168.1.21']);
  });

  test('已关闭 Socket 读取远端地址时安全返回空值', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final socket = await Socket.connect(
      InternetAddress.loopbackIPv4,
      server.port,
    );
    await server.close();
    await socket.close();

    final session = ShareSession();
    expect(session.debugSafeRemoteAddress(socket), isNull);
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

  test('接收文件直接写入磁盘，完成后消息保留本地路径', () async {
    final tempDir =
        await Directory.systemTemp.createTemp('echotone-file-receive');
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((socket) async {
      socket.add(utf8.encode('${jsonEncode({
        'type': 'file',
        'fileName': 'large.bin',
        'size': 3,
        'messageId': 'file-receive-1',
      })}\n'));
      socket.add([1, 2, 3]);
      await socket.flush();
      await socket.close();
    });

    final session = ShareSession();
    session.debugSetReceivedDirectory(tempDir);
    await session.connect(
      LanEndpoint(
        host: InternetAddress.loopbackIPv4.address,
        port: server.port,
      ),
      autoReconnect: false,
    );

    ShareMessage? completed;
    for (var i = 0; i < 50; i++) {
      final matches = session.messages.where(
        (message) =>
            message.type == 'file' &&
            message.id == 'file-receive-1' &&
            message.progress == 1 &&
            message.localPath != null,
      ).toList();
      if (matches.length == 1) {
        completed = matches.single;
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(completed, isNotNull);
    final receivedFile = File(completed!.localPath!);
    expect(await receivedFile.exists(), isTrue);
    expect(await receivedFile.readAsBytes(), [1, 2, 3]);

    session.dispose();
    await server.close();
    await tempDir.delete(recursive: true);
  });

  test('文件接收中断时删除未完成的临时文件', () async {
    final tempDir =
        await Directory.systemTemp.createTemp('echotone-file-partial');
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((socket) async {
      socket.add(utf8.encode('${jsonEncode({
        'type': 'file',
        'fileName': 'partial.bin',
        'size': 100,
        'messageId': 'file-partial-1',
      })}\n'));
      socket.add([1, 2, 3]);
      await socket.flush();
      await socket.close();
    });

    final session = ShareSession();
    session.debugSetReceivedDirectory(tempDir);
    await session.connect(
      LanEndpoint(
        host: InternetAddress.loopbackIPv4.address,
        port: server.port,
      ),
      autoReconnect: false,
    );

    var disconnected = false;
    for (var i = 0; i < 50; i++) {
      if (!session.isConnected) {
        disconnected = true;
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(disconnected, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(tempDir.listSync(), isEmpty);

    session.dispose();
    await server.close();
    await tempDir.delete(recursive: true);
  });

  test('超大投屏分片会触发协议保护并断开，不持续累积内存', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((socket) {
      socket.add(utf8.encode('${jsonEncode({
        'type': 'frame',
        'sequence': 1,
        'partIndex': 0,
        'partCount': 1,
        'payloadSize': 2 * 1024 * 1024,
      })}\n'));
    });

    final session = ShareSession();
    await session.connect(
      LanEndpoint(
        host: InternetAddress.loopbackIPv4.address,
        port: server.port,
      ),
      autoReconnect: false,
    );

    var disconnected = false;
    for (var i = 0; i < 50; i++) {
      if (!session.isConnected) {
        disconnected = true;
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }

    expect(disconnected, isTrue);
    session.dispose();
    await server.close();
  });
}
