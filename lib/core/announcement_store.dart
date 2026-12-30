import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 更新公告首次启动提示的本地状态。
class AnnouncementStore {
  AnnouncementStore._();

  static Future<File> _stateFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/announcement_state.json');
  }

  static Future<bool> shouldShow(String contentKey) async {
    try {
      final file = await _stateFile();
      if (!file.existsSync()) return true;
      final data = jsonDecode(utf8.decode(file.readAsBytesSync()));
      if (data is! Map<String, dynamic>) return true;
      if (data['shown'] != true) return true;
      return data['contentKey'] != contentKey;
    } catch (_) {
      return true;
    }
  }

  static Future<void> markShown(String contentKey) async {
    final file = await _stateFile();
    final payload = jsonEncode({
      'shown': true,
      'contentKey': contentKey,
      'shownAt': DateTime.now().toIso8601String(),
    });
    await file.writeAsBytes(utf8.encode(payload), flush: true);
  }
}
