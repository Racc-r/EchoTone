import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/network/lan_discovery.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('确认回调已监听 Socket 时，LanDiscovery 不再重复 listen', () async {
    const deviceChannel = MethodChannel(
      'com.qikexing.echotone/device_info',
    );
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(deviceChannel, (call) async {
      return <String, dynamic>{};
    });

    final lan = LanDiscovery();
    final endpoint = await lan.startHost(
      pairingCode: '123456',
      port: 0,
    );

    final closed = Completer<void>();
    lan.confirmIncoming = (socket, remote) async {
      // 模拟 ControlSession.attachSocket：它会成为 Socket 数据的唯一监听者。
      socket.listen(
        (_) {},
        onDone: () => closed.complete(),
        onError: (Object error) => closed.completeError(error),
      );
      return true;
    };

    final client = await Socket.connect(
      InternetAddress.loopbackIPv4,
      endpoint.port,
    );
    await client.close();

    await closed.future.timeout(const Duration(seconds: 2));
    await lan.stop();
  });
}
