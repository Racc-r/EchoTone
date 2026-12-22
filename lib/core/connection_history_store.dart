import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 分享连接来源。当前真实连接主要来自局域网；好友中继连接接入后复用同一记录。
enum ConnectionHistorySource {
  lan,
  friend,
}

/// 本机在该次连接中的角色。
enum ConnectionHistoryDirection {
  incoming,
  outgoing,
}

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

  String get sourceLabel {
    switch (source) {
      case ConnectionHistorySource.lan:
        return '局域网设备';
      case ConnectionHistorySource.friend:
        return '好友连接';
    }
  }

  String get directionLabel {
    switch (direction) {
      case ConnectionHistoryDirection.incoming:
        return '对方接入本机';
      case ConnectionHistoryDirection.outgoing:
        return '本机连接对方';
    }
  }

  String get endpointLabel {
    final hostValue = host?.trim() ?? '';
    if (hostValue.isEmpty) return '';
    if (port != null && port! > 0) return '$hostValue:$port';
    return hostValue;
  }

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
      'id': id,
      'peerName': peerName,
      'host': host,
      'port': port,
      'source': source.name,
      'direction': direction.name,
      'connectedAt': connectedAt.toIso8601String(),
    };
  }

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

/// 本地分享连接历史。只保存连接展示所需的最小元数据，不保存消息或文件内容。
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

  /// 退出登录或注销账号时清除本机分享连接历史。
  Future<void> clear() async {
    try {
      final file = await _stateFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {
      // 历史文件清理失败不应阻塞退出登录；下次写入会覆盖旧文件。
    }
  }

  Future<void> record({
    required String peerName,
    String? host,
    int? port,
    ConnectionHistorySource source = ConnectionHistorySource.lan,
    ConnectionHistoryDirection direction =
        ConnectionHistoryDirection.outgoing,
    DateTime? connectedAt,
  }) async {
    final now = connectedAt ?? DateTime.now();
    final trimmedName = peerName.trim().isEmpty ? '未知设备' : peerName.trim();
    final trimmedHost = host?.trim();
    final record = ConnectionHistoryRecord(
      id: '${now.microsecondsSinceEpoch}_${trimmedHost ?? ''}_${direction.name}',
      peerName: trimmedName,
      host: trimmedHost,
      port: port,
      source: source,
      direction: direction,
      connectedAt: now,
    );

    try {
      final records = (await load()).toList();
      records.insert(0, record);
      final trimmed = records.take(maxRecords).toList();
      final file = await _stateFile();
      await file.writeAsBytes(
        utf8.encode(jsonEncode(trimmed.map((item) => item.toJson()).toList())),
        flush: true,
      );
    } catch (_) {
      // 历史记录失败不能影响分享连接主流程。
    }
  }
}
