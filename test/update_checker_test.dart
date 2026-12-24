import 'package:flutter_test/flutter_test.dart';
import 'package:remote_control_app/core/update_checker.dart';

void main() {
  group('UpdateChecker.openDownload', () {
    test('拒绝非官方下载地址，不调用系统浏览器', () async {
      const release = AppReleaseInfo(
        versionName: 'BETA-0.1.0.4-test',
        versionCode: 104,
        releaseUrl: 'https://example.com/download',
        notes: '测试更新',
      );

      expect(await UpdateChecker.openDownload(release), isFalse);
    });

    test('拒绝格式非法的下载地址', () async {
      const release = AppReleaseInfo(
        versionName: 'BETA-0.1.0.4-test',
        versionCode: 104,
        releaseUrl: 'not-a-url',
        notes: '测试更新',
      );

      expect(await UpdateChecker.openDownload(release), isFalse);
    });
  });
}
