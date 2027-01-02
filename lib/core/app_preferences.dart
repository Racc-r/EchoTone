import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 本地持久化的界面/兼容性偏好。
///
/// 这些开关需要跨重启保存；是否启用低 Android 兼容模式还依赖设备 SDK，
/// 最终生效值由 [PlatformCompatibility] 结合本文件的存储值计算。
class AppPreferences extends ChangeNotifier {
  AppPreferences._();

  static final AppPreferences instance = AppPreferences._();

  bool _initialized = false;
  bool _floatingNavigationEnabled = true;
  bool _lowAndroidCompatibilityMode = false;
  Map<String, String> _acceptedAgreements = <String, String>{};

  bool get initialized => _initialized;
  bool get floatingNavigationEnabled => _floatingNavigationEnabled;
  bool get lowAndroidCompatibilityMode => _lowAndroidCompatibilityMode;

  @visibleForTesting
  Directory? debugDirectory;

  Future<void> initialize() async {
    if (_initialized) return;
    try {
      final file = await _stateFile();
      if (file.existsSync()) {
        final raw = jsonDecode(utf8.decode(file.readAsBytesSync()));
        if (raw is Map<String, dynamic>) {
          _floatingNavigationEnabled =
              raw['floatingNavigationEnabled'] as bool? ?? true;
          _lowAndroidCompatibilityMode =
              raw['lowAndroidCompatibilityMode'] as bool? ?? false;
          final accepted = raw['acceptedAgreements'];
          if (accepted is Map) {
            _acceptedAgreements = accepted.map(
              (key, value) => MapEntry(key.toString(), value.toString()),
            );
          }
        }
      }
    } catch (_) {
      // 偏好文件损坏时使用默认值，保证应用仍可启动。
    }
    _initialized = true;
  }

  Future<void> setFloatingNavigationEnabled(bool value) async {
    if (_floatingNavigationEnabled == value) return;
    _floatingNavigationEnabled = value;
    notifyListeners();
    await _save();
  }

  Future<void> setLowAndroidCompatibilityMode(bool value) async {
    if (_lowAndroidCompatibilityMode == value) return;
    _lowAndroidCompatibilityMode = value;
    notifyListeners();
    await _save();
  }

  String? acceptedAgreementVersion(String accountKey) =>
      _acceptedAgreements[accountKey];

  Future<void> acceptAgreement(String accountKey, String version) async {
    if (accountKey.isEmpty || version.isEmpty) return;
    if (_acceptedAgreements[accountKey] == version) return;
    _acceptedAgreements[accountKey] = version;
    notifyListeners();
    await _save();
  }

  Future<File> _stateFile() async {
    final directory = debugDirectory ?? await getApplicationDocumentsDirectory();
    return File('${directory.path}/app_preferences.json');
  }

  Future<void> _save() async {
    try {
      final file = await _stateFile();
      await file.writeAsString(
        jsonEncode(<String, dynamic>{
          'floatingNavigationEnabled': _floatingNavigationEnabled,
          'lowAndroidCompatibilityMode': _lowAndroidCompatibilityMode,
          'acceptedAgreements': _acceptedAgreements,
        }),
        flush: true,
      );
    } catch (_) {
      // 保存失败不影响当前会话；下次启动使用上一次成功保存的值。
    }
  }
}
