import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 更新公告首次启动提示的本地状态。
///
/// 用户首次确认公告后写入本机；后续启动不再弹出。
class AnnouncementStore {
  AnnouncementStore._();

  static Future<File> _stateFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/announcement_state.json');
  }

  static Future<bool> shouldShow() async {
    try {
      final file = await _stateFile();
      if (!file.existsSync()) return true;
      final raw = jsonDecode(utf8.decode(file.readAsBytesSync()))
          as Map<String, dynamic>;
      return raw['shown'] != true;
    } catch (_) {
      return true;
    }
  }

  static Future<void> markShown() async {
    final file = await _stateFile();
    await file.writeAsBytes(
      utf8.encode(
        jsonEncode({
          'shown': true,
          'shownAt': DateTime.now().toIso8601String(),
        }),
      ),
      flush: true,
    );
  }
}
