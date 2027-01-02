import 'dart:async';
import 'dart:convert';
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

  test('主控端发送手动结束帧时，被控端记录为用户主动结束', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final hostSession = ControlSession();

    server.listen((socket) {
      final endpoint = LanEndpoint(
        host: InternetAddress.loopbackIPv4.address,
        port: server.port,
      );
      hostSession.attachSocket(socket, endpoint);
    });

    final client = await Socket.connect(
      InternetAddress.loopbackIPv4,
      server.port,
    );
    client.add(
      utf8.encode('{"type":"connection_closed","reason":"user_end"}\n'),
    );
    await client.flush();

    for (var i = 0; i < 50 && hostSession.isConnected; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }

    expect(hostSession.isConnected, isFalse);
    expect(hostSession.peerEndedManually, isTrue);

    await client.close();
    await hostSession.stop();
    await server.close();
  });

  test('主控端主动结束时会在关闭前发送 connection_closed 帧', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final received = Completer<String>();

    server.listen((socket) {
      socket
          .cast<List<int>>()
          .transform(utf8.decoder)
          .transform(const LineSplitter())
          .listen((line) {
        if (!received.isCompleted) received.complete(line);
      });
    });

    final client = await Socket.connect(
      InternetAddress.loopbackIPv4,
      server.port,
    );
    final masterSession = ControlSession();
    final endpoint = LanEndpoint(
      host: InternetAddress.loopbackIPv4.address,
      port: server.port,
    );
    masterSession.attachSocket(client, endpoint);

    await masterSession.sendConnectionEnded();
    expect(
      await received.future.timeout(const Duration(seconds: 5)),
      '{"type":"connection_closed","reason":"user_end"}',
    );

    await masterSession.stop();
    await server.close();
  });

  test('主动断开后可以再次连接', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final hostSession = ControlSession();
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
    final masterSession = ControlSession();
    await masterSession.connect(endpoint).timeout(const Duration(seconds: 5));
    await masterSession.sendConnectionEnded();
    await masterSession.stop();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await masterSession.connect(endpoint).timeout(const Duration(seconds: 5));
    expect(masterSession.isAccepted, isTrue);
    expect(masterSession.isConnected, isTrue);
    await masterSession.stop();
    await hostSession.stop();
    await server.close();
  });

  test('手动连接会取消等待中的自动重连，不会重复打开 Socket', () async {
    final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final hostSessions = <ControlSession>[];
    var accepted = 0;
    server.listen((socket) {
      accepted++;
      final host = ControlSession();
      hostSessions.add(host);
      final endpoint = LanEndpoint(
        host: InternetAddress.loopbackIPv4.address,
        port: server.port,
      );
      host.attachSocket(socket, endpoint);
      unawaited(host.sendConnectionAccepted());
    });
    final endpoint = LanEndpoint(
      host: InternetAddress.loopbackIPv4.address,
      port: server.port,
    );
    final masterSession = ControlSession();
    await masterSession.connect(endpoint).timeout(const Duration(seconds: 5));
    await hostSessions.first.stop();
    for (var i = 0; i < 120 && !masterSession.isReconnecting; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(masterSession.isReconnecting, isTrue);
    await masterSession.connect(endpoint).timeout(const Duration(seconds: 5));
    expect(masterSession.isAccepted, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 1500));
    expect(accepted, 2);
    await masterSession.stop();
    for (final host in hostSessions) {
      await host.stop();
    }
    await server.close();
  });
}
