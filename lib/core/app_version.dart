import 'update_checker.dart';

/// 构建时可通过 `--dart-define=APP_VERSION_NAME=...` 注入实际包版本。
/// 未注入时保留更新检测中的当前版本常量，避免界面显示为空。
class AppVersion {
  AppVersion._();

  static const String versionName = String.fromEnvironment(
    'APP_VERSION_NAME',
    defaultValue: UpdateChecker.currentVersionName,
  );

  static const int versionCode = int.fromEnvironment(
    'APP_VERSION_CODE',
    defaultValue: UpdateChecker.currentVersionCode,
  );
}
