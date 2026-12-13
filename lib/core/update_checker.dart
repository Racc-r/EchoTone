import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// 后端发布版本信息。版本号、更新说明与下载地址由后端服务保存；
/// 前端只在进入“我的”页后做一次检测并展示提醒弹窗。
class AppReleaseInfo {
  const AppReleaseInfo({
    required this.versionName,
    required this.versionCode,
    required this.releaseUrl,
    required this.notes,
  });

  final String versionName;
  final int versionCode;
  final String releaseUrl;
  final String notes;

  factory AppReleaseInfo.fromMap(Map<String, dynamic> map) => AppReleaseInfo(
        versionName: map['versionName'] as String? ?? '',
        versionCode: (map['versionCode'] as num? ?? 0).toInt(),
        releaseUrl: map['releaseUrl'] as String? ?? '',
        notes: map['notes'] as String? ?? '',
      );
}

class UpdateChecker {
  UpdateChecker._();

  /// 与 android/gradle.properties 中的 Debug versionCode / versionName 保持一致。
  static const int currentVersionCode = 37;
  static const String currentVersionName = 'BETA-0.1.0.0-37.0.1';

  static const String _apiHost =
      'https://echotone.local/echotone/api/v1/app/release';

  static Future<AppReleaseInfo?> check() async {
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(_apiHost)).timeout(
            const Duration(seconds: 8),
          );
      final response = await request.close().timeout(
            const Duration(seconds: 8),
          );
      if (response.statusCode != HttpStatus.ok) return null;
      final text = await response.transform(utf8.decoder).join();
      final decoded = jsonDecode(text) as Map<String, dynamic>;
      final info = AppReleaseInfo.fromMap(decoded);
      if (info.versionCode <= currentVersionCode) return null;
      return info;
    } catch (_) {
      // 后端未部署或网络不可达时静默跳过，不阻塞“我的”页使用。
      return null;
    } finally {
      client.close(force: true);
    }
  }
}
