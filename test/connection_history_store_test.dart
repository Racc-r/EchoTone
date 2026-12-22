import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/core/connection_history_store.dart';

void main() {
  test('连接记录按最新在前持久化，并保留方向与来源', () async {
    final tempDir = await Directory.systemTemp.createTemp('echotone-history');
    final store = ConnectionHistoryStore.instance
      ..debugDirectory = tempDir;

    await store.record(
      peerName: '  测试设备  ',
      host: '192.168.1.8',
      port: 47831,
      direction: ConnectionHistoryDirection.incoming,
      connectedAt: DateTime(2026, 12, 23, 3, 10),
    );
    await store.record(
      peerName: '好友设备',
      source: ConnectionHistorySource.friend,
      direction: ConnectionHistoryDirection.outgoing,
      connectedAt: DateTime(2026, 12, 23, 3, 20),
    );

    final records = await store.load();
    expect(records.length, 2);
    expect(records.first.peerName, '好友设备');
    expect(records.first.source, ConnectionHistorySource.friend);
    expect(records.first.direction, ConnectionHistoryDirection.outgoing);
    expect(records.last.peerName, '测试设备');
    expect(records.last.host, '192.168.1.8');
    expect(records.last.port, 47831);
    expect(records.last.direction, ConnectionHistoryDirection.incoming);
    expect(records.last.endpointLabel, '192.168.1.8:47831');

    await tempDir.delete(recursive: true);
  });

  test('clear 删除本地分享连接历史文件', () async {
    final tempDir = await Directory.systemTemp.createTemp('echotone-history-clear');
    final store = ConnectionHistoryStore.instance
      ..debugDirectory = tempDir;

    await store.record(peerName: '测试设备');
    expect(await store.load(), hasLength(1));

    await store.clear();
    expect(await store.load(), isEmpty);
    expect(
      await File('${tempDir.path}/connection_history.json').exists(),
      isFalse,
    );

    await tempDir.delete(recursive: true);
  });
}
