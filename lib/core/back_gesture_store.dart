import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 预测性返回手势开关的本地持久化。
///
/// 状态文件损坏、目录不可用或字段类型错误时按默认关闭处理，避免设置页崩溃。
class BackGestureStore {
  BackGestureStore();

  @visibleForTesting
  Directory? debugDirectory;

  Future<File> _stateFile() async {
    final directory =
        debugDirectory ?? await getApplicationDocumentsDirectory();
    return File('${directory.path}/back_gesture_state.json');
  }

  Future<bool> loadEnabled() async {
    try {
      final file = await _stateFile();
      if (!file.existsSync()) return false;
      final raw = jsonDecode(utf8.decode(file.readAsBytesSync()));
      if (raw is! Map<String, dynamic>) return false;
      return raw['predictiveBackEnabled'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> saveEnabled(bool enabled) async {
    try {
      final file = await _stateFile();
      await file.writeAsBytes(
        utf8.encode(
          jsonEncode({
            'predictiveBackEnabled': enabled,
            'updatedAt': DateTime.now().toIso8601String(),
          }),
        ),
        flush: true,
      );
    } catch (_) {
      // 持久化失败不阻断本次内存状态；下次启动仍按文件默认值处理。
    }
  }
}
