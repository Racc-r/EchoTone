import 'dart:io';

import 'package:flutter_miuix/miuix.dart';

import '../account/account_controller.dart';
import '../account/api_client.dart';
import 'app_version.dart';

/// 反馈分类。顺序即反馈二级页的展示顺序：6-4-5-3-2-1。
enum FeedbackCategory {
  popup,
  lag,
  crash,
  ui,
  lan,
  network,
}

extension FeedbackCategoryX on FeedbackCategory {
  String get id {
    switch (this) {
      case FeedbackCategory.popup:
        return 'popup';
      case FeedbackCategory.lag:
        return 'lag';
      case FeedbackCategory.crash:
        return 'crash';
      case FeedbackCategory.ui:
        return 'ui';
      case FeedbackCategory.lan:
        return 'lan';
      case FeedbackCategory.network:
        return 'network';
    }
  }

  /// 管理后台“问题分类”列展示的名称。
  String get categoryName {
    switch (this) {
      case FeedbackCategory.popup:
        return '自带弹窗问题';
      case FeedbackCategory.lag:
        return '应用卡顿问题';
      case FeedbackCategory.crash:
        return '应用闪退问题';
      case FeedbackCategory.ui:
        return '动画/UI显示问题';
      case FeedbackCategory.lan:
        return '局域网连接问题';
      case FeedbackCategory.network:
        return '服务器网络问题';
    }
  }

  /// 反馈入口和表单页标题。
  String get entryTitle {
    switch (this) {
      case FeedbackCategory.popup:
        return '提交自带弹窗日志';
      case FeedbackCategory.lag:
        return '提交应用卡顿问题';
      case FeedbackCategory.crash:
        return '提交应用闪退问题';
      case FeedbackCategory.ui:
        return '提交动画/UI显示问题';
      case FeedbackCategory.lan:
        return '提交局域网连接问题';
      case FeedbackCategory.network:
        return '提交服务器网络问题';
    }
  }

  String get entrySubtitle {
    switch (this) {
      case FeedbackCategory.popup:
        return '如您在使用软件的过程中，遇到要求您前来反馈的软件自带弹窗，请通过此入口跳转提交日志。';
      case FeedbackCategory.lag:
        return '如您在使用软件的过程中，遇到各种场景（如切换页面、展开弹窗等）下的卡顿/掉帧问题，请点击此项前往提交问题反馈。';
      case FeedbackCategory.crash:
        return '如您在使用软件的过程中，遇到应用突发的闪退问题，请点击此项前往提交问题反馈。';
      case FeedbackCategory.ui:
        return '如您在使用软件的过程中，遇到动画/UI的显示异常问题，请点击此项前往提交问题反馈。';
      case FeedbackCategory.lan:
        return '如您在使用软件的过程中，遇到控制设备页及分享页的局域网连接问题，请点击此项前往提交问题反馈。';
      case FeedbackCategory.network:
        return '如您在使用软件的过程中，遇到“网络异常”等服务器网络相关提示的问题，请点击此项前往提交问题反馈。';
    }
  }

  /// 每个入口使用不同的 HyperOS 4 矢量图标，便于用户快速区分。
  MiuixVectorIcon get miuixIcon {
    switch (this) {
      case FeedbackCategory.popup:
        return MiuixIcons.os4.report;
      case FeedbackCategory.lag:
        return MiuixIcons.os4.stopwatch;
      case FeedbackCategory.crash:
        return MiuixIcons.os4.report;
      case FeedbackCategory.ui:
        return MiuixIcons.os4.theme;
      case FeedbackCategory.lan:
        return MiuixIcons.os4.link;
      case FeedbackCategory.network:
        return MiuixIcons.os4.cloudFill;
    }
  }

  bool get hasLogSection => this != FeedbackCategory.network;

  /// 日志抓取范围。popup 单独使用异常日志，不参与关键词过滤。
  List<RegExp> get logPatterns {
    switch (this) {
      case FeedbackCategory.popup:
        return const <RegExp>[];
      case FeedbackCategory.lag:
        return <RegExp>[
          RegExp(r'性能记录|帧总耗时|卡顿|掉帧|jank|frame|fps|FrameTiming|buildDuration|rasterDuration',
              caseSensitive: false),
        ];
      case FeedbackCategory.crash:
        return <RegExp>[
          RegExp(r'ERROR|EXCEPTION|Exception|STACK|堆栈|闪退|crash|FlutterError|Zone',
              caseSensitive: false),
        ];
      case FeedbackCategory.ui:
        return <RegExp>[
          RegExp(r'FlutterError|RenderFlex|overflow|layout|动画|UI|渲染|painted|FrameTiming|尺寸|布局',
              caseSensitive: false),
        ];
      case FeedbackCategory.lan:
        return <RegExp>[
          RegExp(r'局域网|组播|广播|UDP|TCP|发现|连接|控制通道|投屏|Socket|socket|LAN|Lan|mDNS|端点|设备',
              caseSensitive: false),
        ];
      case FeedbackCategory.network:
        return const <RegExp>[];
    }
  }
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

  Map<String, dynamic> toJson() {
    return <String, dynamic>{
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
    // 账号资料以服务端当前会话为准；本地资料仅在已加载时作为排障兜底。
    final user = controller.user;
    if (user != null) {
      payload['nickname'] = user.nickname;
      payload['username'] = user.username;
      payload['email'] = user.email;
      payload['phone'] = user.phone;
    }

    try {
      return await ApiClient.instance.post(
        submitPath,
        body: payload,
        token: token,
      );
    } on ApiException catch (error) {
      if (error.statusCode == 429) {
        throw ApiException(
          429,
          error.message.contains('频繁')
              ? error.message
              : '提交过于频繁，请稍后再试（同一账号每分钟最多 5 条）',
        );
      }
      rethrow;
    }
  }

  static String get platformName => Platform.isAndroid ? 'android' : 'unknown';
}
