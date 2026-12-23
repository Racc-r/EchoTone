import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// 更新公告首次启动提示的本地状态。
///
/// 状态按公告内容指纹保存；公告正文变化后，即使旧版本已确认过，
/// 新版本也会再次展示。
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
      final raw = jsonDecode(utf8.decode(file.readAsBytesSync()))
          as Map<String, dynamic>;
      if (raw['shown'] != true) return true;
      return raw['contentKey'] != contentKey;
    } catch (_) {
      return true;
    }
  }

  static Future<void> markShown(String contentKey) async {
    final file = await _stateFile();
    await file.writeAsBytes(
      utf8.encode(
        jsonEncode({
          'shown': true,
          'contentKey': contentKey,
          'shownAt': DateTime.now().toIso8601String(),
        }),
      ),
      flush: true,
    );
  }
}
