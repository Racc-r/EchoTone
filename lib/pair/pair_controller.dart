import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';

/// 验证码配对：被控端生成 6 位数字，主控端输入后校验。
class PairController {
  static const Duration validWindow = Duration(minutes: 10);
  static const Duration refreshLockWindow = Duration(minutes: 15);
  static const Duration connectedRefreshLock = Duration(minutes: 2);

  final Random _random = Random();
  final DateTime Function()? _clock;
  String? _code;
  String? _peerCode;
  DateTime? _generatedAt;
  DateTime? _invalidatedAt;
  bool _invalidated = false;
  bool _codeRevealed = false;
  File? _stateFile;
  bool _loaded = false;

  PairController({DateTime Function()? clock}) : _clock = clock;

  DateTime get _now => _clock?.call() ?? DateTime.now();

  bool get hasPeerCode => _peerCode != null;
  DateTime? get generatedAt => _generatedAt;

  String? get activeCode {
    if (_code == null || !_codeRevealed || codeExpired) return null;
    return _code;
  }

  /// 连接结束后仍可用于重新连接的验证码：只要生成后还在 10 分钟有效期内，
  /// 即使已被标记为不可再次生成，也允许旧主控端用原验证码重连。
  String? get reconnectCode {
    final generatedAt = _generatedAt;
    if (_code == null || !_codeRevealed || generatedAt == null) return null;
    if (_now.difference(generatedAt) > validWindow) return null;
    return _code;
  }

  bool get codeExpired =>
      _invalidated ||
      (_generatedAt != null && _now.difference(_generatedAt!) > validWindow);

  bool get isRefreshLocked {
    final now = _now;
    final invalidatedAt = _invalidatedAt;
    if (invalidatedAt != null) {
      return now.difference(invalidatedAt) < connectedRefreshLock;
    }
    return _generatedAt != null &&
        now.difference(_generatedAt!) < refreshLockWindow;
  }

  String get refreshLockDescription {
    final now = _now;
    final invalidatedAt = _invalidatedAt;
    if (invalidatedAt != null) {
      return now.difference(invalidatedAt) < connectedRefreshLock
          ? '2 分钟内'
          : '已可重新生成';
    }
    return '15 分钟内';
  }

  Future<void> init() async {
    if (_loaded) return;
    try {
      final dir = await getApplicationDocumentsDirectory();
      _stateFile = File('${dir.path}/pair_state.json');
      if (_stateFile!.existsSync()) {
        final raw = jsonDecode(utf8.decode(_stateFile!.readAsBytesSync()))
            as Map<String, dynamic>;
        _restore(raw);
      }
    } catch (_) {
      // 本地状态损坏时按全新会话处理，不阻断配对流程。
    } finally {
      _loaded = true;
    }
  }

  void _restore(Map<String, dynamic> raw) {
    final millis = raw['generatedAt'] as num?;
    if (millis != null) {
      _generatedAt = DateTime.fromMillisecondsSinceEpoch(millis.toInt());
    }
    _code = raw['code'] as String?;
    _codeRevealed = raw['revealed'] as bool? ?? false;
    _invalidated = raw['invalidated'] as bool? ?? false;
    final invalidatedMillis = raw['invalidatedAt'] as num?;
    if (invalidatedMillis != null) {
      _invalidatedAt =
          DateTime.fromMillisecondsSinceEpoch(invalidatedMillis.toInt());
    }
  }

  void markConnectionClosed() {
    _invalidated = true;
    _invalidatedAt = _now;
    // 保留旧验证码用于重连展示；是否还能生成新码由失效时间单独控制。
    unawaited(_persistState());
  }

  PairResult startHost() {
    final now = _now;
    final invalidatedAt = _invalidatedAt;
    if (invalidatedAt != null) {
      if (now.difference(invalidatedAt) < connectedRefreshLock) {
        return PairResult.rejected(currentCode: _code);
      }
    } else if (_generatedAt != null &&
        now.difference(_generatedAt!) < refreshLockWindow) {
      return PairResult.rejected(currentCode: _code);
    }
    final code = (100000 + _random.nextInt(900000)).toString();
    _code = code;
    _generatedAt = now;
    _invalidated = false;
    _invalidatedAt = null;
    _codeRevealed = true;
    unawaited(_persistState());
    return PairResult.ok(code);
  }

  void acceptPeerCode(String code) =>
      _peerCode = code.replaceAll(RegExp(r'\D'), '');

  /// 手动地址或没有验证码的发现报文不能复用上一次对端的验证码。
  void clearPeerCode() {
    _peerCode = null;
  }

  PairVerdict verifyCode(String input) {
    final digits = input.replaceAll(RegExp(r'\D'), '');
    final verifyingPeerCode = _peerCode != null;
    final expected = _peerCode ?? _code;
    if (expected == null) return PairVerdict.missingPeer;
    if (!verifyingPeerCode) {
      if (_invalidated) return PairVerdict.expired;
      if (_generatedAt != null &&
          _now.difference(_generatedAt!) > validWindow) {
        return PairVerdict.expired;
      }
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
          'revealed': _codeRevealed,
          'invalidated': _invalidated,
          'invalidatedAt': _invalidatedAt?.millisecondsSinceEpoch,
        }),
        flush: true,
      );
    } catch (_) {
      // 写入失败不影响本次验证码使用；下次启动会重置冷却状态。
    }
  }
}

enum PairVerdict { ok, missingPeer, mismatch, expired }

class PairResult {
  const PairResult._({required this.ok, this.code, this.currentCode});

  factory PairResult.ok(String code) => PairResult._(ok: true, code: code);

  factory PairResult.rejected({String? currentCode}) =>
      PairResult._(ok: false, currentCode: currentCode);

  final bool ok;
  final String? code;
  final String? currentCode;
}
