import 'dart:io';

import 'package:flutter/material.dart';

import '../account/account_controller.dart';
import '../account/api_client.dart';
import 'app_version.dart';

/// 反馈分类。顺序即反馈二级页的展示顺序：6-4-5-3-2-1。
enum FeedbackCategory { popup, lag, crash, ui, lan, network }

extension FeedbackCategoryX on FeedbackCategory {
  String get id => switch (this) {
        FeedbackCategory.popup => 'popup',
        FeedbackCategory.lag => 'lag',
        FeedbackCategory.crash => 'crash',
        FeedbackCategory.ui => 'ui',
        FeedbackCategory.lan => 'lan',
        FeedbackCategory.network => 'network',
      };

  String get categoryName => switch (this) {
        FeedbackCategory.popup => '自带弹窗问题',
        FeedbackCategory.lag => '应用卡顿问题',
        FeedbackCategory.crash => '应用闪退问题',
        FeedbackCategory.ui => '动画/UI显示问题',
        FeedbackCategory.lan => '局域网连接问题',
        FeedbackCategory.network => '服务器网络问题',
      };

  String get entryTitle => switch (this) {
        FeedbackCategory.popup => '提交自带弹窗日志',
        FeedbackCategory.lag => '提交应用卡顿问题',
        FeedbackCategory.crash => '提交应用闪退问题',
        FeedbackCategory.ui => '提交动画/UI显示问题',
        FeedbackCategory.lan => '提交局域网连接问题',
        FeedbackCategory.network => '提交服务器网络问题',
      };

  String get entrySubtitle => switch (this) {
        FeedbackCategory.popup =>
          '如您在使用软件的过程中，遇到要求您前来反馈的软件自带弹窗，请通过此入口跳转提交日志。',
        FeedbackCategory.lag =>
          '如您在使用软件的过程中，遇到各种场景（如切换页面、展开弹窗等）下的卡顿/掉帧问题，请点击此项前往提交问题反馈。',
        FeedbackCategory.crash =>
          '如您在使用软件的过程中，遇到应用突发的闪退问题，请点击此项前往提交问题反馈。',
        FeedbackCategory.ui =>
          '如您在使用软件的过程中，遇到动画/UI的显示异常问题，请点击此项前往提交问题反馈。',
        FeedbackCategory.lan =>
          '如您在使用软件的过程中，遇到控制设备页及分享页的局域网连接问题，请点击此项前往提交问题反馈。',
        FeedbackCategory.network =>
          '如您在使用软件的过程中，遇到“网络异常”等服务器网络相关提示的问题，请点击此项前往提交问题反馈。',
      };

  IconData get icon => switch (this) {
        FeedbackCategory.popup => Icons.feedback_outlined,
        FeedbackCategory.lag => Icons.speed_outlined,
        FeedbackCategory.crash => Icons.bug_report_outlined,
        FeedbackCategory.ui => Icons.animation_outlined,
        FeedbackCategory.lan => Icons.wifi_outlined,
        FeedbackCategory.network => Icons.cloud_off_outlined,
      };

  bool get hasLogSection => this != FeedbackCategory.network;

  List<RegExp> get logPatterns => switch (this) {
        FeedbackCategory.popup => const <RegExp>[],
        FeedbackCategory.lag => <RegExp>[
            RegExp(
              r'性能记录|帧总耗时|卡顿|掉帧|jank|frame|fps|FrameTiming|buildDuration|rasterDuration|投屏画面|解码器|编码器|画面冻结',
              caseSensitive: false,
            ),
          ],
        FeedbackCategory.crash => <RegExp>[
            RegExp(
              r'ERROR|EXCEPTION|Exception|STACK|堆栈|闪退|crash|FlutterError|Zone',
              caseSensitive: false,
            ),
          ],
        FeedbackCategory.ui => <RegExp>[
            RegExp(
              r'FlutterError|RenderFlex|overflow|layout|动画|UI|渲染|painted|FrameTiming|尺寸|布局',
              caseSensitive: false,
            ),
          ],
        FeedbackCategory.lan => <RegExp>[
            RegExp(
              r'局域网|组播|广播|UDP|TCP|发现|连接|控制通道|投屏|Socket|socket|LAN|Lan|mDNS|端点|设备',
              caseSensitive: false,
            ),
          ],
        FeedbackCategory.network => const <RegExp>[],
      };
}

class FeedbackReport {
  FeedbackReport({
    required this.category,
    required this.description,
    this.problemTime = '',
    this.logContent = '',
    this.nickname = '',
    this.username = '',
    this.email = '',
    this.phone = '',
    String? appVersion,
    int? appVersionCode,
    this.platform = 'android',
  })  : appVersion = appVersion ?? AppVersion.versionName,
        appVersionCode = appVersionCode ?? AppVersion.versionCode;

  final FeedbackCategory category;
  final String description;
  final String problemTime;
  final String logContent;
  final String nickname;
  final String username;
  final String email;
  final String phone;
  final String appVersion;
  final int appVersionCode;
  final String platform;

  Map<String, dynamic> toJson() => <String, dynamic>{
        'category': category.id,
        'categoryName': category.categoryName,
        'entryTitle': category.entryTitle,
        'description': description.trim(),
        'problemTime': problemTime.trim(),
        'logContent': logContent.trim(),
        'nickname': nickname.trim(),
        'username': username.trim(),
        'email': email.trim(),
        'phone': phone.trim(),
        'appVersion': appVersion,
        'appVersionCode': appVersionCode,
        'platform': platform,
        'clientSubmittedAt': DateTime.now().toIso8601String(),
      };
}

class FeedbackService {
  FeedbackService._();

  static const String submitPath = '/feedback/reports';

  static Future<Map<String, dynamic>> submit(FeedbackReport report) async {
    final controller = AccountController.instance;
    final token = controller.token;
    if (token == null || token.isEmpty) {
      throw ApiException(401, '请先登录后再提交反馈');
    }

    final payload = report.toJson();
    final user = controller.user;
    if (user != null) {
      payload['nickname'] = user.nickname;
      payload['username'] = user.username;
      payload['email'] = user.email;
      payload['phone'] = user.phone;
    }

    try {
      final result = await ApiClient.instance.post(
        submitPath,
        body: payload,
        token: token,
      );
      return result;
    } on ApiException catch (error) {
      if (error.statusCode != 429) rethrow;
      if (error.message.contains('频繁')) rethrow;
      throw ApiException(
        429,
        '提交过于频繁，请稍后再试（同一账号每分钟最多 5 条）',
      );
    }
  }

  static String get platformName => Platform.isAndroid ? 'android' : 'unknown';
}
