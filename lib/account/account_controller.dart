import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/bug_report.dart';
import '../core/device_info.dart';
import 'api_client.dart';

class AccountUser {
  const AccountUser({
    required this.id,
    required this.username,
    required this.nickname,
    required this.createdAt,
  });

  final String id;
  final String username;
  final String nickname;
  final int createdAt;

  factory AccountUser.fromMap(Map<String, dynamic> map) => AccountUser(
        id: map['id'] as String? ?? '',
        username: map['username'] as String? ?? '',
        nickname: map['nickname'] as String? ?? '',
        createdAt: (map['createdAt'] as num? ?? 0).toInt(),
      );

  Map<String, dynamic> toMap() => {
        'id': id,
        'username': username,
        'nickname': nickname,
        'createdAt': createdAt,
      };
}

class AccountDevice {
  const AccountDevice({
    required this.deviceId,
    required this.model,
    required this.platform,
    required this.name,
    required this.online,
    required this.relayReady,
    required this.lastSeen,
    required this.isCurrent,
  });

  final String deviceId;
  final String model;
  final String platform;
  final String name;
  final bool online;
  final bool relayReady;
  final int lastSeen;
  final bool isCurrent;

  String get title {
    if (name.trim().isNotEmpty) return name.trim();
    if (model.trim().isNotEmpty) return model.trim();
    return '未命名设备';
  }

  factory AccountDevice.fromMap(Map<String, dynamic> map) => AccountDevice(
        deviceId: map['deviceId'] as String? ?? '',
        model: map['model'] as String? ?? '',
        platform: map['platform'] as String? ?? '',
        name: map['name'] as String? ?? '',
        online: map['online'] as bool? ?? false,
        relayReady: map['relayReady'] as bool? ?? false,
        lastSeen: (map['lastSeen'] as num? ?? 0).toInt(),
        isCurrent: map['isCurrent'] as bool? ?? false,
      );
}

/// 账号状态：登录令牌、用户资料、同账号设备列表与心跳。
class AccountController extends ChangeNotifier {
  AccountController._();

  static final AccountController instance = AccountController._();

  static const Duration _heartbeatInterval = Duration(seconds: 30);

  AccountUser? user;
  String? token;
  List<AccountDevice> devices = const [];
  bool booting = true;
  bool busy = false;
  String? lastError;
  bool registrationOpen = true;
  String serverVersion = '';

  /// 本机是否已开启中继主机；随心跳上报，服务端据此判断“对方设备是否可接入”。
  bool relayReady = false;

  Timer? _heartbeatTimer;
  DeviceIdentity? _identity;
  bool _disposed = false;

  bool get isLoggedIn => token != null && user != null;

  /// 除本机外、处于中继待命状态的设备。
  List<AccountDevice> get remoteDevices => devices
      .where((device) => !device.isCurrent && device.relayReady)
      .toList(growable: false);

  Future<DeviceIdentity> identity() async {
    return _identity ??= await DeviceInfoController.instance.getIdentity();
  }

  Future<File> _statePath() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/account_state.json');
  }

  Future<void> init() async {
    try {
      final file = await _statePath();
      if (await file.exists()) {
        final map = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        token = map['token'] as String?;
        final rawUser = map['user'];
        if (rawUser is Map<String, dynamic>) {
          user = AccountUser.fromMap(rawUser);
        }
      }
    } catch (error) {
      BugReportController.instance.log('读取账号状态失败：$error');
    }
    booting = false;
    _notify();
    unawaited(loadServerInfo());
    if (isLoggedIn) {
      unawaited(refreshDevices());
      _startHeartbeat();
    }
  }

  Future<void> _save() async {
    try {
      final file = await _statePath();
      await file.writeAsString(jsonEncode({
        'token': token,
        'user': user?.toMap(),
      }));
    } catch (error) {
      BugReportController.instance.log('保存账号状态失败：$error');
    }
  }

  Future<Map<String, dynamic>> _devicePayload() async {
    final id = await identity();
    return {
      'deviceId': id.deviceId,
      'model': id.model,
      'platform': Platform.operatingSystem,
      'name': id.model,
    };
  }

  /// 读取服务端能力与版本（是否开放注册等），失败时静默忽略。
  Future<void> loadServerInfo() async {
    try {
      final result = await ApiClient.instance.get('/api/v1/server');
      registrationOpen = result['registration'] as bool? ?? true;
      serverVersion = result['version'] as String? ?? '';
      _notify();
    } catch (_) {
      // 离线时不阻塞界面。
    }
  }

  Future<void> register({
    required String username,
    required String password,
    required String nickname,
  }) async {
    await _run(() async {
      final payload = await _devicePayload();
      final result = await ApiClient.instance.post(
        '/api/v1/auth/register',
        body: {
          'username': username,
          'password': password,
          'nickname': nickname,
          'device': payload,
        },
      );
      await _applyAuth(result);
    });
  }

  Future<void> login({
    required String username,
    required String password,
  }) async {
    await _run(() async {
      final payload = await _devicePayload();
      final result = await ApiClient.instance.post(
        '/api/v1/auth/login',
        body: {
          'username': username,
          'password': password,
          'device': payload,
        },
      );
      await _applyAuth(result);
    });
  }

  Future<void> _applyAuth(Map<String, dynamic> result) async {
    token = result['token'] as String?;
    final rawUser = result['user'];
    if (rawUser is Map<String, dynamic>) {
      user = AccountUser.fromMap(rawUser);
    }
    lastError = null;
    await _save();
    _startHeartbeat();
    await refreshDevices();
  }

  Future<void> logout() async {
    final current = token;
    token = null;
    user = null;
    devices = const [];
    relayReady = false;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _notify();
    await _save();
    if (current != null) {
      try {
        await ApiClient.instance.post('/api/v1/auth/logout', token: current);
      } catch (_) {
        // 本地已经退出，网络失败不阻塞。
      }
    }
  }

  /// 换发新令牌（旧令牌立即作废）；服务端返回 401 时按登录失效处理。
  Future<void> refreshToken() async {
    final current = token;
    if (current == null) return;
    try {
      final result = await ApiClient.instance.post(
        '/api/v1/auth/refresh',
        token: current,
      );
      final next = result['token'] as String?;
      if (next != null && next.isNotEmpty) {
        token = next;
        await _save();
        _notify();
      }
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await _expireSession();
      }
    } catch (_) {
      // 网络抖动时保持现状，下一次心跳再试。
    }
  }

  Future<void> refreshDevices() async {
    final current = token;
    if (current == null) return;
    try {
      final result = await ApiClient.instance.get('/api/v1/devices', token: current);
      final raw = result['devices'];
      if (raw is List) {
        devices = raw
            .whereType<Map<String, dynamic>>()
            .map(AccountDevice.fromMap)
            .toList(growable: false);
        _notify();
      }
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await _expireSession();
      } else {
        lastError = error.message;
        _notify();
      }
    } catch (_) {
      // 忽略瞬时网络错误。
    }
  }

  Future<void> changePassword(String oldPassword, String newPassword) async {
    final current = token;
    if (current == null) throw ApiException(401, '请先登录');
    await ApiClient.instance.post(
      '/api/v1/me/password',
      body: {'oldPassword': oldPassword, 'newPassword': newPassword},
      token: current,
    );
  }

  Future<void> updateNickname(String nickname) async {
    final current = token;
    if (current == null) throw ApiException(401, '请先登录');
    final result = await ApiClient.instance.post(
      '/api/v1/me/profile',
      body: {'nickname': nickname},
      token: current,
    );
    final rawUser = result['user'];
    if (rawUser is Map<String, dynamic>) {
      user = AccountUser.fromMap(rawUser);
      await _save();
      _notify();
    }
  }

  Future<void> _expireSession() async {
    token = null;
    user = null;
    devices = const [];
    relayReady = false;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    await _save();
    _notify();
  }

  Future<void> _run(Future<void> Function() action) async {
    busy = true;
    lastError = null;
    _notify();
    try {
      await action();
    } on ApiException catch (error) {
      lastError = error.message;
      rethrow;
    } catch (error) {
      lastError = '$error';
      rethrow;
    } finally {
      busy = false;
      _notify();
    }
  }

  void _startHeartbeat() {
    _heartbeatTimer?.cancel();
    _heartbeatTimer = Timer.periodic(_heartbeatInterval, (_) {
      unawaited(heartbeat());
    });
    unawaited(heartbeat());
  }

  Future<void> heartbeat() async {
    final current = token;
    if (current == null) return;
    try {
      final payload = await _devicePayload();
      await ApiClient.instance.post(
        '/api/v1/devices/heartbeat',
        body: {'device': payload, 'relay': relayReady},
        token: current,
      );
    } on ApiException catch (error) {
      if (error.isUnauthorized) {
        await _expireSession();
      }
    } catch (_) {
      // 心跳失败不影响前台功能。
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _heartbeatTimer?.cancel();
    super.dispose();
  }
}
