import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/network/control_session.dart';
import 'package:remote_control_app/network/lan_endpoint.dart';

void main() {
  test('被控端确认帧按行协议发送时，主控端能立即完成握手', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final hostSession = ControlSession();
    final masterSession = ControlSession();

    server.listen((socket) {
      final endpoint = LanEndpoint(
        host: InternetAddress.loopbackIPv4.address,
        port: server.port,
      );
      hostSession.attachSocket(socket, endpoint);
      unawaited(hostSession.sendConnectionAccepted());
    });

    final endpoint = LanEndpoint(
      host: InternetAddress.loopbackIPv4.address,
      port: server.port,
    );

    await masterSession
        .connect(endpoint)
        .timeout(const Duration(seconds: 5));

    expect(masterSession.isAccepted, isTrue);
    expect(masterSession.isConnected, isTrue);

    await masterSession.stop();
    await hostSession.stop();
    await server.close();
  });
}
