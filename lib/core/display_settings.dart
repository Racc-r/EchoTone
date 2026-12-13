import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// Persistent display preferences for the Liquid Glass UI.
class DisplaySettings {
  DisplaySettings._();

  static const double defaultGlassTint = 0.45;

  /// 0 = clear, 1 = tinted.
  static final ValueNotifier<double> glassTint =
      ValueNotifier<double>(defaultGlassTint);

  static Future<File> _stateFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/display_settings.json');
  }

  static Future<void> load() async {
    try {
      final file = await _stateFile();
      if (!file.existsSync()) return;
      final raw = jsonDecode(utf8.decode(file.readAsBytesSync()))
          as Map<String, dynamic>;
      final value = raw['glassTint'];
      if (value is num) {
        glassTint.value = value.toDouble().clamp(0.0, 1.0);
      }
    } catch (_) {
      // Keep the default value.
    }
  }

  static Future<void> setGlassTint(double value) async {
    final clamped = value.clamp(0.0, 1.0);
    glassTint.value = clamped;
    try {
      final file = await _stateFile();
      await file.writeAsBytes(
        utf8.encode(jsonEncode({'glassTint': clamped})),
        flush: true,
      );
    } catch (_) {
      // The in-memory value still applies for this session.
    }
  }
}
