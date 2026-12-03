import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';

class PairController {
  static const Duration validWindow = Duration(minutes: 10);
  static const Duration refreshLockWindow = Duration(minutes: 15);

  final Random _random = Random();
  final DateTime Function()? _clock;
  String? _code;
  String? _peerCode;
  DateTime? _generatedAt;
  DateTime? _invalidatedAt;
  bool _invalidated = false;
  File? _stateFile;
  bool _loaded = false;

  PairController({DateTime Function()? clock}) : _clock = clock;

  static const Duration connectedRefreshLock = Duration(minutes: 2);

  DateTime get _now => _clock?.call() ?? DateTime.now();

  bool get hasPeerCode => _peerCode != null;
  DateTime? get generatedAt => _generatedAt;

  String? get activeCode {
    if (_code == null || codeExpired) return null;
    return _code;
  }

  bool get codeExpired => _invalidated || (_generatedAt != null && _now.difference(_generatedAt!) > validWindow);

  bool get isRefreshLocked {
    final now = _now;
    if (_invalidatedAt != null) return now.difference(_invalidatedAt!) < connectedRefreshLock;
    return _generatedAt != null && now.difference(_generatedAt!) < refreshLockWindow;
  }

  String get refreshLockDescription {
    final now = _now;
    if (_invalidatedAt != null) {
      return now.difference(_invalidatedAt!) < connectedRefreshLock ? '2 分钟内' : '已可重新生成';
    }
    return '15 分钟内';
  }

  Future<void> init() async {
    if (_loaded) return;
    try {
      final dir = await getApplicationDocumentsDirectory();
      _stateFile = File('${dir.path}/pair_state.json');
      if (_stateFile!.existsSync()) {
        final raw = jsonDecode(utf8.decode(_stateFile!.readAsBytesSync())) as Map<String, dynamic>;
        final millis = raw['generatedAt'] as num?;
        if (millis != null) _generatedAt = DateTime.fromMillisecondsSinceEpoch(millis.toInt());
        final savedCode = raw['code'] as String?;
        if (savedCode != null && savedCode.isNotEmpty) _code = savedCode;
        _invalidated = raw['invalidated'] as bool? ?? false;
        final invalidatedMillis = raw['invalidatedAt'] as num?;
        if (invalidatedMillis != null) _invalidatedAt = DateTime.fromMillisecondsSinceEpoch(invalidatedMillis.toInt());
      }
    } catch (_) {
    } finally {
      _loaded = true;
    }
  }

  void markConnectionClosed() {
    _invalidated = true;
    _invalidatedAt = _now;
    _code = null;
    unawaited(_persistState());
  }

  PairResult startHost() {
    final now = _now;
    if (_invalidatedAt != null && now.difference(_invalidatedAt!) < connectedRefreshLock) return PairResult.rejected(currentCode: _code);
    if (_invalidatedAt == null && _generatedAt != null && now.difference(_generatedAt!) < refreshLockWindow) return PairResult.rejected(currentCode: _code);
    _code = (100000 + _random.nextInt(900000)).toString();
    _generatedAt = now;
    _invalidated = false;
    _invalidatedAt = null;
    unawaited(_persistState());
    return PairResult.ok(_code!);
  }

  void acceptPeerCode(String code) => _peerCode = code.replaceAll(RegExp(r'\D'), '');

  PairVerdict verifyCode(String input) {
    final digits = input.replaceAll(RegExp(r'\D'), '');
    final verifyingPeerCode = _peerCode != null;
    final expected = _peerCode ?? _code;
    if (expected == null) return PairVerdict.missingPeer;
    if (!verifyingPeerCode) {
      if (_invalidated) return PairVerdict.expired;
      if (_generatedAt != null && _now.difference(_generatedAt!) > validWindow) return PairVerdict.expired;
    }
    return expected == digits ? PairVerdict.ok : PairVerdict.mismatch;
  }

  Future<void> _persistState() async {
    final file = _stateFile;
    final generatedAt = _generatedAt;
    if (file == null || generatedAt == null) return;
    try {
      await file.writeAsString(
        jsonEncode({
          'generatedAt': generatedAt.millisecondsSinceEpoch,
          'code': _code,
          'invalidated': _invalidated,
          'invalidatedAt': _invalidatedAt?.millisecondsSinceEpoch,
        }),
        flush: true,
      );
    } catch (_) {}
  }
}

enum PairVerdict { ok, missingPeer, mismatch, expired }

class PairResult {
  final bool ok;
  final String? code;
  final String? currentCode;

  const PairResult._({required this.ok, this.code, this.currentCode});

  factory PairResult.ok(String code) => PairResult._(ok: true, code: code);

  factory PairResult.rejected({String? currentCode}) => PairResult._(ok: false, currentCode: currentCode);
}
