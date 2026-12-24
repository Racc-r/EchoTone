import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:url_launcher/url_launcher.dart';

/// 后端发布版本信息。版本号、更新说明与下载地址由后端服务保存；
/// 前端只在进入“我的”页后做一次检测并展示提醒弹窗。
class AppReleaseInfo {
  const AppReleaseInfo({
    required this.versionName,
    required this.versionCode,
    required this.releaseUrl,
    required this.notes,
    this.sizeBytes = 0,
    this.sha256 = '',
  });

  final String versionName;
  final int versionCode;
  final String releaseUrl;
  final String notes;
  final int sizeBytes;
  final String sha256;

  factory AppReleaseInfo.fromMap(Map<String, dynamic> map) => AppReleaseInfo(
        versionName: map['versionName'] as String? ?? '',
        versionCode: (map['versionCode'] as num? ?? 0).toInt(),
        releaseUrl: map['releaseUrl'] as String? ?? '',
        notes: map['notes'] as String? ?? '',
        sizeBytes: (map['sizeBytes'] as num? ?? 0).toInt(),
        sha256: map['sha256'] as String? ?? '',
      );

  bool get hasValidDownloadUrl {
    final uri = Uri.tryParse(releaseUrl);
    return uri != null &&
        uri.scheme == 'https' &&
        uri.host == 'echotone.xingchenwang.cn' &&
        uri.path == '/api/v1/app/download';
  }
}

enum UpdateCheckStatus {
  available,
  upToDate,
  unavailable,
}

class UpdateCheckResult {
  const UpdateCheckResult(this.status, {this.release});

  final UpdateCheckStatus status;
  final AppReleaseInfo? release;

  bool get isAvailable => status == UpdateCheckStatus.available;
}

class UpdateChecker {
  UpdateChecker._();

  /// 与 android/app/build.gradle.kts 的 Release `versionCode` 保持一致。
  /// 更新判断只比较整数 versionCode，不比较 versionName 或构建日期。
  static const int currentVersionCode = 104;
  static const String currentVersionName =
      'BETA-0.1.0.4-261225.0.1';

  static const String _apiHost =
      'https://echotone.xingchenwang.cn/api/v1/app/release';

  static Future<UpdateCheckResult> checkWithStatus() async {
    final client = HttpClient();
    try {
      final request = await client
          .getUrl(Uri.parse(_apiHost))
          .timeout(const Duration(seconds: 8));
      final response = await request.close().timeout(
            const Duration(seconds: 8),
          );
      if (response.statusCode != HttpStatus.ok) {
        return const UpdateCheckResult(UpdateCheckStatus.unavailable);
      }
      final text = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(text) as Map<String, dynamic>;
      final info = AppReleaseInfo.fromMap(decoded);
      if (info.versionCode <= 0 ||
          info.versionName.trim().isEmpty ||
          !info.hasValidDownloadUrl) {
        return const UpdateCheckResult(UpdateCheckStatus.unavailable);
      }
      if (info.versionCode <= currentVersionCode) {
        return const UpdateCheckResult(UpdateCheckStatus.upToDate);
      }
      return UpdateCheckResult(UpdateCheckStatus.available, release: info);
    } catch (_) {
      // 后端未部署或网络不可达时，自动检测保持静默；手动检测需要明确反馈。
      return const UpdateCheckResult(UpdateCheckStatus.unavailable);
    } finally {
      client.close(force: true);
    }
  }

  static Future<AppReleaseInfo?> check() async {
    final result = await checkWithStatus();
    return result.isAvailable ? result.release : null;
  }

  /// 交给系统浏览器或下载器打开 APK 下载地址。
  /// 返回 false 表示下载地址不合法或当前设备没有可用的外部应用。
  static Future<bool> openDownload(AppReleaseInfo release) async {
    if (!release.hasValidDownloadUrl) return false;
    try {
      return await launchUrl(
        Uri.parse(release.releaseUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      return false;
    }
  }
}
