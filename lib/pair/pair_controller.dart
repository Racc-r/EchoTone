import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path_provider/path_provider.dart';

/// 验证码配对：被控端生成 6 位数字，主控端输入后校验。
///
/// 时效规则：
/// - 验证码生成后 10 分钟内有效；本次启动手动生成前界面保持星号遮罩，已生成且未失效的验证码在应用重启后继续显示；
/// - 未被连接过时，生成后 15 分钟内不允许再次生成；被连接导致失效后，冷却缩短为 2 分钟；
/// - 失效时间、生成时间与已生成标记写入本地文件，应用进程被杀掉后再次启动仍受冷却与有效期约束。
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
  bool _codeRevealed = false;
  File? _stateFile;
  bool _loaded = false;

  PairController({DateTime Function()? clock}) : _clock = clock;

  static const Duration connectedRefreshLock = Duration(minutes: 2);

  DateTime get _now => _clock?.call() ?? DateTime.now();

  bool get hasPeerCode => _peerCode != null;
  DateTime? get generatedAt => _generatedAt;

  /// 仅在本次启动已生成、且 10 分钟有效期内对外暴露验证码；其余状态返回空，由界面显示遮罩。
  String? get activeCode {
    if (_code == null || !_codeRevealed || codeExpired) return null;
    return _code;
  }

  bool get codeExpired =>
      _invalidated ||
      (_generatedAt != null && _now.difference(_generatedAt!) > validWindow);

  bool get isRefreshLocked {
    final now = _now;
    if (_invalidatedAt != null) {
      return now.difference(_invalidatedAt!) < connectedRefreshLock;
    }
    return _generatedAt != null &&
        now.difference(_generatedAt!) < refreshLockWindow;
  }

  String get refreshLockDescription {
    final now = _now;
    if (_invalidatedAt != null) {
      return now.difference(_invalidatedAt!) < connectedRefreshLock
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
        final millis = raw['generatedAt'] as num?;
        if (millis != null) {
          _generatedAt = DateTime.fromMillisecondsSinceEpoch(millis.toInt());
        }
        // 恢复验证码、生成时间、失效与冷却状态；已生成且未失效的验证码在重启后继续显示。
        _code = raw['code'] as String?;
        _codeRevealed = raw['revealed'] as bool? ?? false;
        _invalidated = raw['invalidated'] as bool? ?? false;
        final invalidatedMillis = raw['invalidatedAt'] as num?;
        if (invalidatedMillis != null) {
          _invalidatedAt =
              DateTime.fromMillisecondsSinceEpoch(invalidatedMillis.toInt());
        }
      }
    } catch (_) {
      // 本地状态损坏时按全新会话处理，不阻断配对流程。
    } finally {
      _loaded = true;
    }
  }

  /// 对端关闭连接后，验证码立即失效；再次生成冷却从连接结束时刻起算 2 分钟。
  void markConnectionClosed() {
    _invalidated = true;
    _invalidatedAt = _now;
    _code = null;
    _codeRevealed = false;
    unawaited(_persistState());
  }

  /// 生成新验证码；未连接过时距上次生成 15 分钟内拒绝，被连接失效后冷却 2 分钟。
  PairResult startHost() {
    final now = _now;
    if (_invalidatedAt != null &&
        now.difference(_invalidatedAt!) < connectedRefreshLock) {
      return PairResult.rejected(currentCode: _code);
    }
    if (_invalidatedAt == null &&
        _generatedAt != null &&
        now.difference(_generatedAt!) < refreshLockWindow) {
      return PairResult.rejected(currentCode: _code);
    }
    _code = (100000 + _random.nextInt(900000)).toString();
    _generatedAt = now;
    _invalidated = false;
    _invalidatedAt = null;
    _codeRevealed = true;
    unawaited(_persistState());
    return PairResult.ok(_code!);
  }

  /// 主控端通过 BLE 广播读到被控端验证码后，登记到对端验证码槽位。
  void acceptPeerCode(String code) =>
      _peerCode = code.replaceAll(RegExp(r'\D'), '');

  PairVerdict verifyCode(String input) {
    final digits = input.replaceAll(RegExp(r'\D'), '');
    final verifyingPeerCode = _peerCode != null;
    final expected = _peerCode ?? _code;
    if (expected == null) return PairVerdict.missingPeer;

    // 对端验证码只做本次配对数字匹配；本机被控端的失效/过期状态不能反向淘汰主控端收到的对端码。
    if (!verifyingPeerCode) {
      if (_invalidated) return PairVerdict.expired;
      if (_generatedAt != null) {
        final expired = _now.difference(_generatedAt!) > validWindow;
        if (expired) return PairVerdict.expired;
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
  final bool ok;
  final String? code;
  final String? currentCode;

  const PairResult._({required this.ok, this.code, this.currentCode});

  factory PairResult.ok(String code) => PairResult._(ok: true, code: code);

  factory PairResult.rejected({String? currentCode}) =>
      PairResult._(ok: false, currentCode: currentCode);
}
