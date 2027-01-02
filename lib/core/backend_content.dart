import 'dart:async';

import 'package:flutter/foundation.dart';

import '../account/account_controller.dart';
import '../account/api_client.dart';
import 'connection_history_store.dart';
import 'device_info.dart';
import 'notification_controller.dart';

/// 反馈历史中的一条官方回复。
class FeedbackReplyItem {
  const FeedbackReplyItem({
    required this.id,
    required this.content,
    this.authorName = 'EchoTone 官方',
    this.createdAt,
  });

  final String id;
  final String content;
  final String authorName;
  final DateTime? createdAt;

  factory FeedbackReplyItem.fromMap(Map<String, dynamic> map) {
    return FeedbackReplyItem(
      id: _stringValue(map, const ['id', 'replyId']) ?? '',
      content: _stringValue(map, const ['content', 'message', 'reply']) ?? '',
      authorName:
          _stringValue(map, const ['authorName', 'author', 'senderName']) ??
              'EchoTone 官方',
      createdAt: _dateValue(
        _firstValue(map, const ['createdAt', 'repliedAt', 'time']),
      ),
    );
  }
}

/// 反馈记录与处理进度。
class FeedbackReportEntry {
  const FeedbackReportEntry({
    required this.id,
    required this.categoryName,
    required this.description,
    required this.status,
    required this.statusLabel,
    required this.createdAt,
    required this.updatedAt,
    required this.unread,
    required this.replies,
    this.problemTime = '',
    this.progressNote = '',
  });

  final String id;
  final String categoryName;
  final String description;
  final String problemTime;
  final String status;
  final String statusLabel;
  final String progressNote;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final bool unread;
  final List<FeedbackReplyItem> replies;

  String get displayStatus {
    if (statusLabel.trim().isNotEmpty) {
      final label = statusLabel.trim();
      if (label == '已忽略' || label == '忽略' || label == 'ignored') {
        return '暂不处理';
      }
      return label;
    }
    return switch (status.trim().toLowerCase()) {
      'processing' => '处理中',
      'resolved' => '已解决',
      'ignored' || 'closed' => '暂不处理',
      'pending' || '' => '待处理',
      _ => status,
    };
  }

  factory FeedbackReportEntry.fromMap(Map<String, dynamic> map) {
    final repliesRaw = _firstValue(
      map,
      const ['replies', 'officialReplies', 'responses'],
    );
    final replies = repliesRaw is List
        ? repliesRaw
            .whereType<Map>()
            .map(
              (item) => FeedbackReplyItem.fromMap(
                Map<String, dynamic>.from(item),
              ),
            )
            .toList()
        : const <FeedbackReplyItem>[];
    return FeedbackReportEntry(
      id: _stringValue(map, const ['id', 'reportId']) ?? '',
      categoryName: _stringValue(
            map,
            const ['categoryName', 'category', 'typeName'],
          ) ??
          '问题反馈',
      description:
          _stringValue(map, const ['description', 'content', 'message']) ?? '',
      problemTime: _stringValue(map, const ['problemTime', 'occurredAt']) ?? '',
      status: _stringValue(map, const ['status', 'state']) ?? '',
      statusLabel:
          _stringValue(map, const ['statusLabel', 'progressLabel', 'label']) ??
              '',
      progressNote: _stringValue(
            map,
            const ['progressNote', 'progress', 'latestProgress', 'remark'],
          ) ??
          '',
      createdAt: _dateValue(
        _firstValue(map, const ['createdAt', 'submittedAt', 'created']),
      ),
      updatedAt: _dateValue(
        _firstValue(map, const ['updatedAt', 'lastUpdatedAt', 'updated']),
      ),
      unread: map['unread'] == true || map['read'] == false,
      replies: replies,
    );
  }
}

class FeedbackHistoryResult {
  const FeedbackHistoryResult({
    required this.items,
    required this.unreadCount,
  });

  final List<FeedbackReportEntry> items;
  final int unreadCount;

  static const empty = FeedbackHistoryResult(items: [], unreadCount: 0);
}

/// 软件内系统通知。
class SystemNotificationItem {
  const SystemNotificationItem({
    required this.id,
    required this.title,
    required this.body,
    required this.routePath,
    required this.createdAt,
    required this.unread,
    this.pushTitle = '',
    this.pushBody = '',
  });

  final String id;
  final String title;
  final String body;
  final String routePath;
  final DateTime? createdAt;
  final bool unread;
  final String pushTitle;
  final String pushBody;

  factory SystemNotificationItem.fromMap(Map<String, dynamic> map) {
    final route = _stringValue(
      map,
      const ['routePath', 'pagePath', 'targetPath', 'route', 'path', 'link'],
    );
    final push = map['push'] is Map
        ? Map<String, dynamic>.from(map['push'] as Map)
        : const <String, dynamic>{};
    return SystemNotificationItem(
      id: _stringValue(map, const ['id', 'notificationId']) ?? '',
      title: _stringValue(map, const ['title', 'name']) ?? '系统通知',
      body: _stringValue(map, const ['body', 'content', 'message']) ?? '',
      pushTitle: _stringValue(map, const ['pushTitle']) ??
          _stringValue(push, const ['title']) ??
          '',
      pushBody: _stringValue(map, const ['pushBody']) ??
          _stringValue(push, const ['body']) ??
          '',
      routePath: route ?? '',
      createdAt: _dateValue(
        _firstValue(map, const ['createdAt', 'publishedAt', 'time']),
      ),
      unread: map['unread'] == true || map['read'] == false,
    );
  }
}

class SystemNotificationResult {
  const SystemNotificationResult({
    required this.items,
    required this.unreadCount,
  });

  final List<SystemNotificationItem> items;
  final int unreadCount;

  static const empty = SystemNotificationResult(items: [], unreadCount: 0);
}

class OfficialAnnouncement {
  const OfficialAnnouncement({
    required this.id,
    required this.title,
    required this.body,
    required this.publishedAt,
  });

  final String id;
  final String title;
  final String body;
  final DateTime? publishedAt;

  factory OfficialAnnouncement.fromMap(Map<String, dynamic> map) {
    return OfficialAnnouncement(
      id: _stringValue(map, const ['id', 'announcementId']) ?? '',
      title: _stringValue(map, const ['title', 'name']) ?? '官方公告',
      body: _stringValue(map, const ['body', 'content']) ?? '',
      publishedAt: _dateValue(
        _firstValue(map, const ['publishedAt', 'createdAt', 'time']),
      ),
    );
  }
}

class AppUpdateNote {
  const AppUpdateNote({
    required this.id,
    required this.versionName,
    required this.title,
    required this.body,
    required this.publishedAt,
  });

  final String id;
  final String versionName;
  final String title;
  final String body;
  final DateTime? publishedAt;

  factory AppUpdateNote.fromMap(Map<String, dynamic> map) {
    final version =
        _stringValue(map, const ['versionName', 'version', 'versionLabel']) ?? '';
    return AppUpdateNote(
      id: _stringValue(map, const ['id', 'updateId']) ?? version,
      versionName: version,
      title: _stringValue(map, const ['title', 'name']) ??
          (version.isEmpty ? '近期更新' : version),
      body: _stringValue(map, const ['body', 'content', 'notes']) ?? '',
      publishedAt: _dateValue(
        _firstValue(map, const ['publishedAt', 'createdAt', 'time']),
      ),
    );
  }
}

class AgreementSection {
  const AgreementSection({required this.title, required this.items});

  final String title;
  final List<String> items;
}

class AgreementDocument {
  const AgreementDocument({
    required this.version,
    required this.title,
    required this.updatedAt,
    required this.sections,
    required this.content,
  });

  final String version;
  final String title;
  final DateTime? updatedAt;
  final List<AgreementSection> sections;
  final String content;

  factory AgreementDocument.fromMap(Map<String, dynamic> map) {
    final sections = <AgreementSection>[];
    final rawSections = map['sections'];
    if (rawSections is List) {
      for (final raw in rawSections) {
        if (raw is! Map) continue;
        final sectionMap = Map<String, dynamic>.from(raw);
        final itemsRaw = sectionMap['items'] ?? sectionMap['paragraphs'];
        final items = itemsRaw is List
            ? itemsRaw.map((item) => item.toString()).toList()
            : const <String>[];
        final title = _stringValue(sectionMap, const ['title', 'name']) ?? '';
        if (title.isNotEmpty || items.isNotEmpty) {
          sections.add(AgreementSection(title: title, items: items));
        }
      }
    }
    return AgreementDocument(
      version: _stringValue(
            map,
            const ['version', 'versionName', 'revision', 'hash'],
          ) ??
          '',
      title: _stringValue(map, const ['title', 'name']) ?? 'EchoTone用户注册协议',
      updatedAt: _dateValue(
        _firstValue(map, const ['updatedAt', 'publishedAt', 'effectiveAt']),
      ),
      sections: sections,
      content: _stringValue(map, const ['content', 'body', 'text']) ?? '',
    );
  }
}

class BackendServices {
  BackendServices._();

  static String? _serverToken() {
    final controller = AccountController.instance;
    if (!controller.isLoggedIn || controller.localSession) return null;
    final token = controller.token;
    if (token == null || token.isEmpty) return null;
    return token;
  }

  static Future<FeedbackHistoryResult> fetchFeedbackReports() async {
    final token = _serverToken();
    if (token == null) return FeedbackHistoryResult.empty;
    final result = await ApiClient.instance.get('/feedback/reports', token: token);
    final items = _extractList(result, const ['items', 'reports', 'records']);
    final unread = _intValue(result, const ['unreadCount', 'unread']) ??
        items.where((item) => item['unread'] == true || item['read'] == false).length;
    return FeedbackHistoryResult(
      items: items
          .map(FeedbackReportEntry.fromMap)
          .where((item) => item.id.isNotEmpty)
          .toList(),
      unreadCount: unread,
    );
  }

  static Future<int> markFeedbackRead(Iterable<String> ids) async {
    final token = _serverToken();
    final idList = ids.where((id) => id.isNotEmpty).toList();
    if (token == null || idList.isEmpty) return 0;
    final result = await ApiClient.instance.post(
      '/feedback/reports/read',
      token: token,
      body: <String, dynamic>{'ids': idList},
    );
    return _intValue(result, const ['unreadCount', 'unread']) ?? 0;
  }

  static Future<SystemNotificationResult> fetchNotifications() async {
    final token = _serverToken();
    if (token == null) return SystemNotificationResult.empty;
    final result = await ApiClient.instance.get('/notifications', token: token);
    final items =
        _extractList(result, const ['items', 'notifications', 'records']);
    final unread = _intValue(result, const ['unreadCount', 'unread']) ??
        items.where((item) => item['unread'] == true || item['read'] == false).length;
    return SystemNotificationResult(
      items: items
          .map(SystemNotificationItem.fromMap)
          .where((item) => item.id.isNotEmpty)
          .toList(),
      unreadCount: unread,
    );
  }

  static Future<int> markNotificationsRead({
    Iterable<String>? ids,
    bool all = false,
  }) async {
    final token = _serverToken();
    if (token == null) return 0;
    final idList = ids?.where((id) => id.isNotEmpty).toList() ?? const <String>[];
    if (!all && idList.isEmpty) return 0;
    final result = await ApiClient.instance.post(
      '/notifications/read',
      token: token,
      body: <String, dynamic>{
        if (all) 'all': true,
        if (!all) 'ids': idList,
      },
    );
    return _intValue(result, const ['unreadCount', 'unread']) ?? 0;
  }

  static Future<List<OfficialAnnouncement>> fetchOfficialAnnouncements() async {
    final token = _serverToken();
    final result = await ApiClient.instance.get(
      '/official-announcements',
      token: token,
    );
    final items = _extractList(
      result,
      const ['items', 'announcements', 'records'],
    );
    return items
        .map(OfficialAnnouncement.fromMap)
        .where((item) => item.id.isNotEmpty || item.body.isNotEmpty)
        .toList();
  }

  static Future<List<AppUpdateNote>> fetchUpdateNotes({int limit = 3}) async {
    final token = _serverToken();
    final result = await ApiClient.instance.get(
      '/app/update-notes?limit=$limit',
      token: token,
    );
    final items = _extractList(
      result,
      const ['items', 'updates', 'records', 'notes'],
    );
    return items
        .map(AppUpdateNote.fromMap)
        .where((item) => item.body.isNotEmpty || item.title.isNotEmpty)
        .take(limit)
        .toList();
  }

  static Future<AgreementDocument?> fetchAgreement() async {
    final token = _serverToken();
    final result = await ApiClient.instance.get(
      '/agreements/registration',
      token: token,
    );
    final document = AgreementDocument.fromMap(result);
    if (document.version.isEmpty &&
        document.sections.isEmpty &&
        document.content.trim().isEmpty) {
      return null;
    }
    return document;
  }

  static Future<void> acceptAgreement(String version) async {
    final token = _serverToken();
    if (token == null || version.isEmpty) return;
    await ApiClient.instance.post(
      '/agreements/registration/accept',
      token: token,
      body: <String, dynamic>{'version': version},
    );
  }

  static Future<bool?> fetchConnectionRecordRetention() async {
    final token = _serverToken();
    if (token == null) return null;
    final result = await ApiClient.instance.get(
      '/me/connection-record-retention',
      token: token,
    );
    final enabled = result['enabled'];
    return enabled is bool ? enabled : null;
  }

  static Future<bool?> setConnectionRecordRetention(bool enabled) async {
    final token = _serverToken();
    if (token == null) return null;
    final result = await ApiClient.instance.post(
      '/me/connection-record-retention',
      token: token,
      body: <String, dynamic>{'enabled': enabled},
    );
    final saved = result['enabled'];
    return saved is bool ? saved : enabled;
  }

  /// 获取服务端连接记录。前端只展示既有 lan / friend 类型，其他后端新增类型
  /// 仅后台可见。
  static Future<List<ConnectionHistoryRecord>> fetchConnectionRecords() async {
    final token = _serverToken();
    if (token == null) return const <ConnectionHistoryRecord>[];
    final result = await ApiClient.instance.get(
      '/connection-records?limit=200',
      token: token,
    );
    final items = _extractList(result, const ['items', 'records', 'connections']);
    final parsed = <ConnectionHistoryRecord>[];
    for (final item in items) {
      final source = (item['source'] ?? '').toString().toLowerCase();
      if (source != 'lan' && source != 'friend') continue;
      final record = ConnectionHistoryRecord.fromJson(item);
      if (record.id.isEmpty) continue;
      parsed.add(record);
    }
    parsed.sort((a, b) => b.connectedAt.compareTo(a.connectedAt));
    return parsed;
  }

  static Future<void> uploadConnectionRecord(
    ConnectionHistoryRecord record,
  ) async {
    final token = _serverToken();
    if (token == null) return;
    String deviceModel = '';
    String platform = '';
    try {
      final identity = await DeviceInfoController.instance.getIdentity();
      deviceModel = identity.model;
      platform = 'android';
    } catch (_) {
      // 设备型号取不到时仍上传连接记录；后台仍可按账号查看使用情况。
    }
    await ApiClient.instance.post(
      '/connection-records',
      token: token,
      body: <String, dynamic>{
        ...record.toJson(),
        'deviceModel': deviceModel,
        'platform': platform,
      },
    );
  }
}

/// 应用内未读状态中心：登录后定时拉取反馈与系统通知未读数，并作为软件内
/// 通知和系统通知提醒的前端分发点。
class BackendContentCenter extends ChangeNotifier {
  BackendContentCenter._();

  static final BackendContentCenter instance = BackendContentCenter._();

  Timer? _timer;
  bool _initialized = false;
  bool _fetching = false;
  bool _hasNotificationBaseline = false;
  Set<String> _notifiedIds = <String>{};
  int _unreadFeedback = 0;
  int _unreadNotifications = 0;

  int get unreadFeedback => _unreadFeedback;
  int get unreadNotifications => _unreadNotifications;

  Future<void> initialize() async {
    if (_initialized) return;
    _initialized = true;
    AccountController.instance.addListener(_onAccountChanged);
    final account = AccountController.instance;
    if (account.isLoggedIn && !account.localSession) {
      _startPolling();
      await refresh();
    }
  }

  void _startPolling() {
    _timer ??= Timer.periodic(const Duration(seconds: 30), (_) {
      if (AccountController.instance.isLoggedIn) {
        unawaited(refresh());
      }
    });
  }

  void _stopPolling() {
    _timer?.cancel();
    _timer = null;
  }

  void _onAccountChanged() {
    final account = AccountController.instance;
    if (!account.isLoggedIn || account.localSession) {
      _stopPolling();
      _unreadFeedback = 0;
      _unreadNotifications = 0;
      _hasNotificationBaseline = false;
      _notifiedIds = <String>{};
      notifyListeners();
      return;
    }
    _startPolling();
    unawaited(refresh());
  }

  /// 释放主界面持有的轮询和监听，供应用退出/测试清理使用。
  void shutdown() {
    _stopPolling();
    AccountController.instance.removeListener(_onAccountChanged);
    _initialized = false;
    _fetching = false;
    _hasNotificationBaseline = false;
    _notifiedIds = <String>{};
    _unreadFeedback = 0;
    _unreadNotifications = 0;
  }

  Future<void> refresh() async {
    if (_fetching) return;
    final account = AccountController.instance;
    if (!account.isLoggedIn || account.localSession) {
      if (_unreadFeedback != 0 || _unreadNotifications != 0) {
        _unreadFeedback = 0;
        _unreadNotifications = 0;
        notifyListeners();
      }
      return;
    }
    _fetching = true;
    try {
      final results = await Future.wait<Object>([
        BackendServices.fetchFeedbackReports(),
        BackendServices.fetchNotifications(),
      ]);
      final feedback = results[0] as FeedbackHistoryResult;
      final notifications = results[1] as SystemNotificationResult;
      _unreadFeedback = feedback.unreadCount;
      _unreadNotifications = notifications.unreadCount;

      if (!_hasNotificationBaseline) {
        _notifiedIds = notifications.items
            .where((item) => item.unread)
            .map((item) => item.id)
            .toSet();
        _hasNotificationBaseline = true;
      } else {
        for (final item in notifications.items) {
          if (!item.unread || _notifiedIds.contains(item.id)) continue;
          _notifiedIds.add(item.id);
          unawaited(
            NotificationController.instance.showSystemNotification(
              id: item.id,
              title: item.pushTitle.trim().isEmpty
                  ? item.title
                  : item.pushTitle.trim(),
              body: item.pushBody.trim().isEmpty
                  ? item.body
                  : item.pushBody.trim(),
              routePath: item.routePath,
            ),
          );
        }
      }
      notifyListeners();
    } catch (_) {
      // 后端尚未提供这些接口时静默保留上一次未读数；不影响主流程。
    } finally {
      _fetching = false;
    }
  }

  Future<void> markNotificationsRead({
    Iterable<String>? ids,
    bool all = false,
  }) async {
    try {
      final remaining = await BackendServices.markNotificationsRead(
        ids: ids,
        all: all,
      );
      _unreadNotifications = remaining;
      notifyListeners();
    } catch (_) {
      // 打开通知页后即使标记接口失败，也在本地清除红点，稍后轮询重新校正。
      if (all) {
        _unreadNotifications = 0;
        notifyListeners();
      }
    }
  }

  Future<void> markFeedbackRead(Iterable<String> ids) async {
    try {
      final remaining = await BackendServices.markFeedbackRead(ids);
      _unreadFeedback = remaining;
      notifyListeners();
    } catch (_) {}
  }

  @visibleForTesting
  void debugReset() {
    _timer?.cancel();
    _timer = null;
    _initialized = false;
    _fetching = false;
    _hasNotificationBaseline = false;
    _notifiedIds = <String>{};
    _unreadFeedback = 0;
    _unreadNotifications = 0;
  }
}

dynamic _firstValue(Map<String, dynamic> map, List<String> keys) {
  for (final key in keys) {
    if (map.containsKey(key)) return map[key];
  }
  return null;
}

String? _stringValue(Map<String, dynamic> map, List<String> keys) {
  final value = _firstValue(map, keys);
  if (value is String) return value;
  if (value is num) return value.toString();
  return null;
}

int? _intValue(Map<String, dynamic> map, List<String> keys) {
  final value = _firstValue(map, keys);
  if (value is num) return value.round();
  if (value is String) return int.tryParse(value);
  return null;
}

DateTime? _dateValue(dynamic raw) {
  if (raw is DateTime) return raw;
  if (raw is num) {
    final value = raw.toInt();
    if (value <= 0) return null;
    return DateTime.fromMillisecondsSinceEpoch(
      value < 100000000000 ? value * 1000 : value,
    );
  }
  if (raw is String) {
    final text = raw.trim();
    if (text.isEmpty) return null;
    final parsed = DateTime.tryParse(text);
    if (parsed != null) return parsed;
    final epoch = int.tryParse(text);
    if (epoch != null && epoch > 0) {
      return DateTime.fromMillisecondsSinceEpoch(
        epoch < 100000000000 ? epoch * 1000 : epoch,
      );
    }
  }
  return null;
}

List<Map<String, dynamic>> _extractList(
  Map<String, dynamic> result,
  List<String> keys,
) {
  for (final key in keys) {
    final raw = result[key];
    if (raw is List) {
      return raw
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList();
    }
  }
  return const <Map<String, dynamic>>[];
}
