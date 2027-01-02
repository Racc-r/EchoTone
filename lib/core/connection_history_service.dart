import 'dart:async';

import 'package:flutter/foundation.dart';

import '../account/account_controller.dart';
import 'backend_content.dart';
import 'connection_history_store.dart';

/// 账号维度的连接记录策略：
/// - 无账号或本地测试账号：默认关闭，不保留本地局域网连接记录；
/// - 登录后端账号：默认开启，服务端记录在登录后恢复到本地；
/// - 退出登录或关闭留存时清空本地局域网连接记录。
class ConnectionHistoryService extends ChangeNotifier {
  ConnectionHistoryService._();

  static final ConnectionHistoryService instance = ConnectionHistoryService._();

  bool _initialized = false;
  bool _available = false;
  bool _enabled = false;
  bool _syncing = false;
  String? _accountKey;
  String? _syncedKey;
  bool _guestCleared = false;
  int _generation = 0;

  bool get available => _available;
  bool get enabled => _enabled;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    AccountController.instance.addListener(_onAccountChanged);
    await _reconcile();
  }

  void _onAccountChanged() {
    unawaited(_reconcile());
  }

  String? _currentAccountKey() {
    final account = AccountController.instance;
    if (!account.isLoggedIn || account.localSession) return null;
    final user = account.user;
    if (user == null) return null;
    if (user.id.isNotEmpty) return user.id;
    return user.username;
  }

  Future<void> _reconcile() async {
    final account = AccountController.instance;
    if (account.booting) return;
    final generation = ++_generation;
    final key = _currentAccountKey();

    if (key == null) {
      if (_guestCleared && _accountKey == null) return;
      _available = false;
      _enabled = false;
      _accountKey = null;
      _syncedKey = null;
      _guestCleared = true;
      notifyListeners();
      await ConnectionHistoryStore.instance.clear();
      return;
    }

    if (_syncedKey == key && _accountKey == key) return;
    _guestCleared = false;
    _accountKey = key;
    _available = true;
    final previousOwner = await ConnectionHistoryStore.instance.loadOwner();
    if (previousOwner != key) {
      // 旧账号记录不跨账号保留；同时兼容旧版本没有 owner 标记的本地记录。
      if (previousOwner != null) {
        await ConnectionHistoryStore.instance.clear();
      }
      await ConnectionHistoryStore.instance.saveOwner(key);
      _enabled = true;
      if (generation == _generation) notifyListeners();
    }

    try {
      final remoteEnabled =
          await BackendServices.fetchConnectionRecordRetention();
      if (generation != _generation) return;
      _enabled = remoteEnabled ?? true;
      notifyListeners();
      if (_enabled) {
        await _restoreAccountRecords(generation);
      } else {
        await ConnectionHistoryStore.instance.clear();
        await ConnectionHistoryStore.instance.saveOwner(key);
      }
      if (generation == _generation) _syncedKey = key;
    } catch (_) {
      // 登录时服务端暂不可达：按“登录账号默认开启”先允许本地留存，稍后
      // 账号中心刷新时会再次校正。
      if (generation != _generation) return;
      if (!_enabled) {
        _enabled = true;
        notifyListeners();
      }
    }
  }

  Future<void> _restoreAccountRecords(int generation) async {
    if (_syncing) return;
    _syncing = true;
    try {
      final local = await ConnectionHistoryStore.instance.load();
      final remote = await BackendServices.fetchConnectionRecords();
      if (generation != _generation) return;
      final merged = <String, ConnectionHistoryRecord>{
        for (final item in remote) item.id: item,
        for (final item in local) item.id: item,
      };
      final records = merged.values.toList()
        ..sort((a, b) => b.connectedAt.compareTo(a.connectedAt));
      await ConnectionHistoryStore.instance.replaceAll(records);
      // 本地上次上传失败或旧版本遗留的连接记录补传到服务端。
      final remoteIds = remote.map((item) => item.id).toSet();
      for (final item in local) {
        if (remoteIds.contains(item.id)) continue;
        try {
          await BackendServices.uploadConnectionRecord(item);
        } catch (_) {
          // 单条上传失败不阻塞其余记录恢复，下次登录继续补传。
        }
      }
    } catch (_) {
      // 服务端记录读取失败时保留本地缓存，等待下一次刷新。
    } finally {
      _syncing = false;
    }
  }

  Future<bool> setEnabled(bool value) async {
    if (!_available) return false;
    final previous = _enabled;
    _enabled = value;
    notifyListeners();
    try {
      final saved = await BackendServices.setConnectionRecordRetention(value);
      _enabled = saved ?? value;
      if (_enabled) {
        await _restoreAccountRecords(_generation);
      } else {
        await ConnectionHistoryStore.instance.clear();
        final key = _accountKey;
        if (key != null) await ConnectionHistoryStore.instance.saveOwner(key);
      }
      notifyListeners();
      return true;
    } catch (_) {
      _enabled = previous;
      notifyListeners();
      return false;
    }
  }

  /// 记录一次连接；仅在账号开启留存时写入本地并上传服务端。
  Future<void> record({
    required String peerName,
    String? host,
    int? port,
    ConnectionHistorySource source = ConnectionHistorySource.lan,
    ConnectionHistoryDirection direction = ConnectionHistoryDirection.outgoing,
    DateTime? connectedAt,
  }) async {
    if (!_available || !_enabled) return;
    await ConnectionHistoryStore.instance.record(
      peerName: peerName,
      host: host,
      port: port,
      source: source,
      direction: direction,
      connectedAt: connectedAt,
    );
    final records = await ConnectionHistoryStore.instance.load();
    if (records.isEmpty) return;
    try {
      await BackendServices.uploadConnectionRecord(records.first);
    } catch (_) {
      // 上传失败保留本地记录，下次登录/恢复时补传。
    }
  }

  @visibleForTesting
  void debugReset() {
    _initialized = false;
    _available = false;
    _enabled = false;
    _syncing = false;
    _accountKey = null;
    _syncedKey = null;
    _guestCleared = false;
    _generation++;
  }
}
