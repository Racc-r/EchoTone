import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

enum ConnectionHistorySource { lan, friend }

enum ConnectionHistoryDirection { incoming, outgoing }

class ConnectionHistoryRecord {
  const ConnectionHistoryRecord({
    required this.id,
    required this.peerName,
    required this.connectedAt,
    this.host,
    this.port,
    this.source = ConnectionHistorySource.lan,
    this.direction = ConnectionHistoryDirection.outgoing,
  });

  final String id;
  final String peerName;
  final String? host;
  final int? port;
  final ConnectionHistorySource source;
  final ConnectionHistoryDirection direction;
  final DateTime connectedAt;

  String get sourceLabel => switch (source) {
        ConnectionHistorySource.lan => '局域网设备',
        ConnectionHistorySource.friend => '好友连接',
      };

  String get directionLabel => switch (direction) {
        ConnectionHistoryDirection.incoming => '对方接入本机',
        ConnectionHistoryDirection.outgoing => '本机连接对方',
      };

  String get endpointLabel {
    final value = host?.trim() ?? '';
    if (value.isEmpty) return '';
    if (port != null && port! > 0) return '$value:$port';
    return value;
  }

  Map<String, dynamic> toJson() => <String, dynamic>{
        'id': id,
        'peerName': peerName,
        'host': host,
        'port': port,
        'source': source.name,
        'direction': direction.name,
        'connectedAt': connectedAt.toIso8601String(),
      };

  factory ConnectionHistoryRecord.fromJson(Map<String, dynamic> json) {
    final connectedAt = DateTime.tryParse(json['connectedAt'] as String? ?? '');
    return ConnectionHistoryRecord(
      id: json['id'] as String? ?? '',
      peerName: json['peerName'] as String? ?? '未知设备',
      host: json['host'] as String?,
      port: (json['port'] as num?)?.toInt(),
      source: ConnectionHistorySource.values.firstWhere(
        (value) => value.name == json['source'],
        orElse: () => ConnectionHistorySource.lan,
      ),
      direction: ConnectionHistoryDirection.values.firstWhere(
        (value) => value.name == json['direction'],
        orElse: () => ConnectionHistoryDirection.outgoing,
      ),
      connectedAt: connectedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
    );
  }
}

/// 本地分享连接历史。只保存连接展示所需的最小元数据。
class ConnectionHistoryStore {
  ConnectionHistoryStore._();

  static final ConnectionHistoryStore instance = ConnectionHistoryStore._();
  static const int maxRecords = 200;

  @visibleForTesting
  Directory? debugDirectory;

  Future<File> _stateFile() async {
    final directory =
        debugDirectory ?? await getApplicationDocumentsDirectory();
    return File('${directory.path}/connection_history.json');
  }

  Future<List<ConnectionHistoryRecord>> load() async {
    try {
      final file = await _stateFile();
      if (!file.existsSync()) return const <ConnectionHistoryRecord>[];
      final raw = jsonDecode(utf8.decode(file.readAsBytesSync()));
      if (raw is! List) return const <ConnectionHistoryRecord>[];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(ConnectionHistoryRecord.fromJson)
          .where((record) => record.connectedAt.millisecondsSinceEpoch > 0)
          .toList();
    } catch (_) {
      return const <ConnectionHistoryRecord>[];
    }
  }

  Future<void> clear() async {
    try {
      final file = await _stateFile();
      if (await file.exists()) {
        await file.delete();
      }
      final owner = await _ownerFile();
      if (await owner.exists()) {
        await owner.delete();
      }
    } catch (_) {
      // 清理失败不阻塞退出登录；下次写入会覆盖旧文件。
    }
  }

  Future<File> _ownerFile() async {
    final directory =
        debugDirectory ?? await getApplicationDocumentsDirectory();
    return File('${directory.path}/connection_history_owner.txt');
  }

  Future<String?> loadOwner() async {
    try {
      final file = await _ownerFile();
      if (!await file.exists()) return null;
      final value = (await file.readAsString()).trim();
      return value.isEmpty ? null : value;
    } catch (_) {
      return null;
    }
  }

  Future<void> saveOwner(String owner) async {
    try {
      final file = await _ownerFile();
      await file.writeAsString(owner.trim(), flush: true);
    } catch (_) {
      // 归属标记保存失败不阻塞连接；下次登录会再次校正。
    }
  }

  /// 用服务端返回的账号记录替换本地缓存（登录后恢复、关闭留存时清空）。
  Future<void> replaceAll(Iterable<ConnectionHistoryRecord> records) async {
    try {
      final trimmed = records.take(maxRecords).toList();
      final file = await _stateFile();
      final encoded = jsonEncode(trimmed.map((item) => item.toJson()).toList());
      await file.writeAsBytes(utf8.encode(encoded), flush: true);
    } catch (_) {
      // 缓存恢复失败不影响服务器端数据；下次登录重试。
    }
  }

  Future<void> record({
    required String peerName,
    String? host,
    int? port,
    ConnectionHistorySource source = ConnectionHistorySource.lan,
    ConnectionHistoryDirection direction = ConnectionHistoryDirection.outgoing,
    DateTime? connectedAt,
  }) async {
    final now = connectedAt ?? DateTime.now();
    final name = peerName.trim();
    final peer = name.isEmpty ? '未知设备' : name;
    final trimmedHost = host?.trim();
    final record = ConnectionHistoryRecord(
      id: '${now.microsecondsSinceEpoch}_${trimmedHost ?? ''}_${direction.name}',
      peerName: peer,
      host: trimmedHost,
      port: port,
      source: source,
      direction: direction,
      connectedAt: now,
    );

    try {
      final records = (await load()).toList()..insert(0, record);
      final trimmed = records.take(maxRecords);
      final file = await _stateFile();
      final encoded = jsonEncode(trimmed.map((item) => item.toJson()).toList());
      await file.writeAsBytes(utf8.encode(encoded), flush: true);
    } catch (_) {
      // 历史记录失败不能影响分享连接主流程。
    }
  }
}
