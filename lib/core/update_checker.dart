import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:url_launcher/url_launcher.dart';

import 'app_version.dart';

/// 后端发布版本信息。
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

  factory AppReleaseInfo.fromMap(Map<String, dynamic> map) {
    return AppReleaseInfo(
      versionName: map['versionName'] as String? ?? '',
      versionCode: (map['versionCode'] as num? ?? 0).toInt(),
      releaseUrl: map['releaseUrl'] as String? ?? '',
      notes: map['notes'] as String? ?? '',
      sizeBytes: (map['sizeBytes'] as num? ?? 0).toInt(),
      sha256: map['sha256'] as String? ?? '',
    );
  }

  bool get hasValidDownloadUrl {
    final uri = Uri.tryParse(releaseUrl);
    if (uri == null) return false;
    return uri.scheme == 'https' &&
        uri.host == 'echotone.xingchenwang.cn' &&
        uri.path == '/api/v1/app/download';
  }
}

enum UpdateCheckStatus { available, upToDate, unavailable }

class UpdateCheckResult {
  const UpdateCheckResult(this.status, {this.release});

  final UpdateCheckStatus status;
  final AppReleaseInfo? release;

  bool get isAvailable => status == UpdateCheckStatus.available;
}

class UpdateChecker {
  UpdateChecker._();

  static const String _apiHost =
      'https://echotone.xingchenwang.cn/api/v1/app/release';
  static const Duration _timeout = Duration(seconds: 8);

  static Future<UpdateCheckResult> checkWithStatus() async {
    final client = HttpClient();
    try {
      final request =
          await client.getUrl(Uri.parse(_apiHost)).timeout(_timeout);
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) {
        return const UpdateCheckResult(UpdateCheckStatus.unavailable);
      }
      final text = await response.transform(utf8.decoder).join();
      final map = jsonDecode(text) as Map<String, dynamic>;
      final info = AppReleaseInfo.fromMap(map);
      if (info.versionCode <= 0 ||
          info.versionName.trim().isEmpty ||
          !info.hasValidDownloadUrl) {
        return const UpdateCheckResult(UpdateCheckStatus.unavailable);
      }
      if (info.versionCode <= AppVersion.versionCode) {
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
