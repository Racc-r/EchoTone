import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// 预测性返回手势开关的本地持久化。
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
      return raw is Map<String, dynamic> &&
          raw['predictiveBackEnabled'] == true;
    } catch (_) {
      return false;
    }
  }

  Future<void> saveEnabled(bool enabled) async {
    try {
      final file = await _stateFile();
      final payload = jsonEncode({
        'predictiveBackEnabled': enabled,
        'updatedAt': DateTime.now().toIso8601String(),
      });
      await file.writeAsBytes(utf8.encode(payload), flush: true);
    } catch (_) {
      // 持久化失败不阻断本次内存状态；下次启动仍按文件默认值处理。
    }
  }
}
