import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../core/bug_report.dart';
import '../core/connection_history_store.dart';
import '../core/device_info.dart';
import '../core/verification_code.dart';
import 'api_client.dart';
import 'demo_account.dart';

/// 账号协议同意状态本地持久化。协议正文见 [lib/ui/agreement_page.dart]。
class AgreementConsentStore {
  AgreementConsentStore._();

  static const String _fileName = 'agreement_consent.json';

  static Future<File> _statePath() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/$_fileName');
  }

  static Future<bool> loadConsent() async {
    try {
      final file = await _statePath();
      if (!await file.exists()) return false;
      final map = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      return map['agreed'] == true;
    } catch (error) {
      BugReportController.instance.log('读取协议同意状态失败：$error');
      return false;
    }
  }

  static Future<void> saveConsent(bool agreed) async {
    try {
      final file = await _statePath();
      await file.writeAsString(jsonEncode(<String, dynamic>{'agreed': agreed}));
    } catch (error) {
      BugReportController.instance.log('保存协议同意状态失败：$error');
    }
  }
}

class AccountUser {
  const AccountUser({
    required this.id,
    required this.username,
    required this.nickname,
    required this.bio,
    required this.phone,
    required this.email,
    required this.tier,
    required this.createdAt,
  });

  final String id;
  final String username;
  final String nickname;
  final String bio;
  final String phone;
  final String email;
  final String tier;
  final int createdAt;

  factory AccountUser.fromMap(Map<String, dynamic> map) => AccountUser(
        id: map['id'] as String? ?? '',
        username: map['username'] as String? ?? '',
        nickname: map['nickname'] as String? ?? '',
        bio: map['bio'] as String? ?? '',
        phone: map['phone'] as String? ?? '',
        email: map['email'] as String? ?? '',
        tier: map['tier'] as String? ?? 'none',
        createdAt: (map['createdAt'] as num? ?? 0).toInt(),
      );

  AccountUser copyWith({
    String? phone,
    String? email,
  }) {
    return AccountUser(
      id: id,
      username: username,
      nickname: nickname,
      bio: bio,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      tier: tier,
      createdAt: createdAt,
    );
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'username': username,
        'nickname': nickname,
        'bio': bio,
        'phone': phone,
        'email': email,
        'tier': tier,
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

/// 注销结果：明确区分服务端账号是否已删除、本机会话资料是否已清除。
class AccountDeletionResult {
  const AccountDeletionResult({
    required this.serverDeleted,
    required this.localCleared,
    this.note,
  });

  /// 服务端账号记录是否已被删除。后端尚未提供注销端点时恒为 `false`。
  final bool serverDeleted;

  /// 本机保存的会话令牌、用户资料与设备列表是否已清除。
  final bool localCleared;

  /// 面向调用方的补充说明（本地演示账号 / 端点缺失等）。
  final String? note;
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

  Timer? _heartbeatTimer;
  DeviceIdentity? _identity;
  bool _localSession = false;
  bool _disposed = false;

  bool get isLoggedIn => token != null && user != null;

  /// 当前是否为仅保存在本机的演示账号会话。
  bool get localSession => _localSession;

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
        final map =
            jsonDecode(await file.readAsString()) as Map<String, dynamic>;
        token = map['token'] as String?;
        final rawUser = map['user'];
        if (rawUser is Map<String, dynamic>) {
          user = AccountUser.fromMap(rawUser);
        }
        final storedLocalSession = map['localSession'] == true;
        _localSession = storedLocalSession ||
            (token ?? '').startsWith('local-demo-');
      }
    } catch (error) {
      BugReportController.instance.log('读取账号状态失败：$error');
    }

    final migratedDemoUser = migrateLocalDemoContact(
      user: user,
      localSession: _localSession,
      token: token,
    );
    if (migratedDemoUser != null) {
      user = migratedDemoUser;
      _localSession = true;
      await _save();
    }

    booting = false;
    _notify();
    if (isLoggedIn && !_localSession) {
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
        'localSession': _localSession,
      }));
    } catch (error) {
      BugReportController.instance.log('保存账号状态失败：$error');
    }
  }

  /// 删除本机账号状态文件（仅 token / user / localSession 三项；
  /// 密码、登录方式等本就不持久化到磁盘，无需额外清理）。
  /// 协议同意记录由 [AgreementConsentStore] 单独管理，不在此处删除。
  Future<void> _deleteStateFile() async {
    try {
      final file = await _statePath();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (error) {
      BugReportController.instance.log('清除本机账号状态文件失败：$error');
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

  /// 发送手机号 / 邮箱验证码；后端接口预留，字段为 [identifier] 与 [purpose]。
  Future<void> sendVerificationCode({
    required String identifier,
    String purpose = 'register',
  }) async {
    await _run(() async {
      await ApiClient.instance.post(
        '/auth/verification-code',
        body: {
          'identifier': identifier,
          'purpose': purpose,
        },
      );
    });
  }

  Future<void> register({
    required String identifier,
    required String verificationCode,
    required String password,
    required String username,
    required String nickname,
    required String bio,
  }) async {
    verificationCode = normalizeVerificationCode(verificationCode);
    await _run(() async {
      final payload = await _devicePayload();
      final result = await ApiClient.instance.post(
        '/auth/register',
        body: {
          'identifier': identifier,
          'verificationCode': verificationCode,
          'password': password,
          'username': username,
          'nickname': nickname,
          'bio': bio,
          'device': payload,
        },
      );
      await _applyAuth(result);
    });
  }

  Future<void> login({
    required String identifier,
    required String verificationCode,
    String? password,
  }) async {
    verificationCode = normalizeVerificationCode(verificationCode);
    await _run(() async {
      final demo = _matchDemoAccount(
        identifier: identifier,
        password: password,
        verificationCode: verificationCode,
      );
      if (demo != null) {
        await _applyLocalDemo(demo);
        return;
      }
      final payload = await _devicePayload();
      final result = await ApiClient.instance.post(
        '/auth/login',
        body: {
          'identifier': identifier,
          'verificationCode': verificationCode,
          if (password != null && password.isNotEmpty) 'password': password,
          'device': payload,
        },
      );
      await _applyAuth(result);
    });
  }

  DemoAccount? _matchDemoAccount({
    required String identifier,
    String? password,
    required String verificationCode,
  }) {
    final name = identifier.trim().toLowerCase();
    final secret = (password != null && password.isNotEmpty)
        ? password
        : verificationCode;
    if (name.isEmpty || secret.isEmpty) return null;
    for (final account in DemoAccount.accounts) {
      if (account.username == name && account.password == secret) {
        return account;
      }
    }
    return null;
  }

  /// 旧版本可能已把测试账号资料写入本地会话。启动时按当前本地账号定义迁移
  /// 手机号和邮箱，避免用户退出重登前仍看到旧值。
  @visibleForTesting
  static AccountUser? migrateLocalDemoContact({
    required AccountUser? user,
    required bool localSession,
    String? token,
  }) {
    if (user == null) return null;
    final isLocalDemo = localSession ||
        (token ?? '').startsWith('local-demo-');
    if (!isLocalDemo) return null;

    final username = user.username.trim().toLowerCase();
    DemoAccount? demo;
    for (final candidate in DemoAccount.accounts) {
      if (candidate.username == username) {
        demo = candidate;
        break;
      }
    }
    if (demo == null) return null;
    if (user.phone == demo.phone && user.email == demo.email) return null;
    return user.copyWith(phone: demo.phone, email: demo.email);
  }

  Future<void> _applyLocalDemo(DemoAccount account) async {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    token = 'local-demo-${account.username}';
    user = AccountUser(
      id: account.id,
      username: account.username,
      nickname: account.nickname,
      bio: '本地测试账号',
      phone: account.phone,
      email: account.email,
      tier: 'none',
      createdAt: now,
    );
    devices = const [];
    _localSession = true;
    lastError = null;
    await _save();
    _notify();
  }

  Future<void> _applyAuth(Map<String, dynamic> result) async {
    token = result['token'] as String?;
    _localSession = false;
    final rawUser = result['user'];
    if (rawUser is Map<String, dynamic>) {
      user = AccountUser.fromMap(rawUser);
    }
    lastError = null;
    // 先持久化并通知登录态，避免设备列表慢或失败时注册页拿不到 user、
    // 已消费验证码却无法进入资料页。设备列表属于辅助信息，不阻塞注册完成。
    await _save();
    _notify();
    _startHeartbeat();
    unawaited(refreshDevices());
  }

  Future<void> logout() async {
    final current = token;
    final wasLocal = _localSession;
    await _clearLocalSession();
    if (current != null && !wasLocal) {
      try {
        await ApiClient.instance.post('/auth/logout', token: current);
      } catch (_) {
        // 本地已经退出，网络失败不阻塞。
      }
    }
  }

  /// 清除本机保存的会话令牌、用户资料、设备列表并停止心跳；
  /// 同时删除账号状态文件，不保留空 token / 密码 / 记住登录等残留字段。
  Future<void> _clearLocalSession() async {
    token = null;
    user = null;
    devices = const [];
    _localSession = false;
    _heartbeatTimer?.cancel();
    _heartbeatTimer = null;
    _notify();
    await _deleteStateFile();
    await ConnectionHistoryStore.instance.clear();
  }

  /// 注销当前账号。
  ///
  /// 本地演示账号不写入服务端：仅清除本机会话资料，返回
  /// [AccountDeletionResult.serverDeleted] 为 `false`、[AccountDeletionResult.localCleared]
  /// 为 `true`。远程账号必须保留当前 token 并调用 `DELETE /me/account`；
  /// 只有服务端明确返回成功后才清除本机会话。网络错误或鉴权失败时保留登录态，
  /// 由调用方提示用户重试，不能先退出再注销。
  Future<AccountDeletionResult> deleteAccount() async {
    final current = token;
    if (current == null) {
      return const AccountDeletionResult(
        serverDeleted: false,
        localCleared: true,
        note: '当前未登录，无本机会话资料',
      );
    }
    if (_localSession) {
      await _clearLocalSession();
      return const AccountDeletionResult(
        serverDeleted: false,
        localCleared: true,
        note: '本地演示账号仅保存在本机，会话资料已清除',
      );
    }
    await ApiClient.instance.request(
      'DELETE',
      '/me/account',
      token: current,
    );
    await _clearLocalSession();
    return const AccountDeletionResult(
      serverDeleted: true,
      localCleared: true,
    );
  }

  Future<void> refreshDevices() async {
    final current = token;
    if (current == null) return;
    if (_localSession) {
      devices = const [];
      _notify();
      return;
    }
    try {
      final result =
          await ApiClient.instance.get('/devices', token: current);
      final raw = result['devices'];
      if (raw is List) {
        devices = raw
            .whereType<Map<String, dynamic>>()
            .map(AccountDevice.fromMap)
            .toList(growable: false);
        _notify();
      }
    } on ApiException catch (error) {
      if (error.statusCode == 401) {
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
      '/me/password',
      body: {'oldPassword': oldPassword, 'newPassword': newPassword},
      token: current,
    );
    // 服务端修改密码后会撤销该账号的全部会话，包括当前 token。
    await _clearLocalSession();
  }

  /// 验证码重置密码：手机号 / 邮箱 + 验证码 + 新密码。
  Future<void> resetPassword({
    required String identifier,
    required String verificationCode,
    required String newPassword,
  }) async {
    verificationCode = normalizeVerificationCode(verificationCode);
    await ApiClient.instance.post(
      '/auth/reset-password',
      body: {
        'identifier': identifier,
        'verificationCode': verificationCode,
        'newPassword': newPassword,
      },
    );
  }

  /// 从后端账号服务区重新拉取当前账号资料，保存成功后刷新本地状态。
  Future<void> fetchCurrentUser() async {
    final current = token;
    if (current == null || _localSession) return;
    final result = await ApiClient.instance.get('/me', token: current);
    final rawUser = result['user'];
    final map = rawUser is Map<String, dynamic> ? rawUser : result;
    user = AccountUser.fromMap(map);
    await _save();
    _notify();
  }

  /// 保存登录后个人资料页的昵称与简介。
  Future<AccountUser?> updateProfile({
    required String username,
    required String nickname,
    required String bio,
  }) {
    return _saveProfile('/me/profile',
      username: username,
      nickname: nickname,
      bio: bio,
    );
  }

  /// 保存注册流程专属资料页中的用户名、昵称与简介。
  Future<AccountUser?> completeRegistrationProfile({
    required String username,
    required String nickname,
    required String bio,
  }) {
    return _saveProfile('/me/registration-profile',
      username: username,
      nickname: nickname,
      bio: bio,
    );
  }

  Future<AccountUser?> _saveProfile(
    String path, {
    required String username,
    required String nickname,
    required String bio,
  }) async {
    final current = token;
    if (current == null) throw ApiException(401, '请先登录');
    final currentUser = user;
    if (_localSession && currentUser != null) {
      user = AccountUser(
        id: currentUser.id,
        username: username,
        nickname: nickname.isEmpty ? username : nickname,
        bio: bio,
        phone: currentUser.phone,
        email: currentUser.email,
        tier: currentUser.tier,
        createdAt: currentUser.createdAt,
      );
      await _save();
      _notify();
      return user;
    }
    await ApiClient.instance.post(
      path,
      body: {
        'username': username,
        'nickname': nickname,
        'bio': bio,
      },
      token: current,
    );
    await fetchCurrentUser();
    return user;
  }

  Future<void> _expireSession() async {
    token = null;
    user = null;
    devices = const [];
    _heartbeatTimer?.cancel();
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
    if (current == null || _localSession) return;
    try {
      final payload = await _devicePayload();
      await ApiClient.instance.post(
        '/devices/heartbeat',
        body: {'device': payload},
        token: current,
      );
    } on ApiException catch (error) {
      if (error.statusCode == 401) {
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
