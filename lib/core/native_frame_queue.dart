import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

/// Rust 原生帧队列 FFI 绑定。
/// Android 加载 Rust crate 产出的 `libremote_control_native.so`；
/// 后续把编码前色彩转换与帧压缩也放到 Rust crate。
class NativeFrameQueue {
  static const String _androidLibrary = 'libremote_control_native.so';

  DynamicLibrary? _library;
  int Function(Pointer<Uint8>, int)? _pushFrame;
  int Function()? _frameCount;
  void Function()? _navReset;
  double Function(double)? _navPush;
  int Function(Pointer<Uint8>, int, int)? _peerSeen;
  void Function()? _peerClear;
  int Function()? _nextMessageId;
  bool _initialized = false;

  /// 懒加载并兜底：Rust 库未随 APK 打包或符号缺失时，不让首页直接崩溃。
  bool ensureInitialized() {
    if (_initialized) return _library != null;
    try {
      if (!Platform.isAndroid) {
        return false;
      }
      _library = DynamicLibrary.open(_androidLibrary);
      _pushFrame = _library!.lookupFunction<
          Int32 Function(Pointer<Uint8>, IntPtr),
          int Function(Pointer<Uint8>, int)>('rc_push_frame');
      _frameCount =
          _library!.lookupFunction<Int32 Function(), int Function()>('rc_frame_count');
      _navReset = _library!.lookupFunction<Void Function(), void Function()>('rc_nav_reset');
      _navPush = _library!.lookupFunction<
          Double Function(Double),
          double Function(double)>('rc_nav_push_position');
      _peerSeen = _library!.lookupFunction<
          Int32 Function(Pointer<Uint8>, IntPtr, Int32),
          int Function(Pointer<Uint8>, int, int)>('rc_peer_seen');
      _peerClear = _library!.lookupFunction<Void Function(), void Function()>('rc_peer_clear');
      _nextMessageId =
          _library!.lookupFunction<Int32 Function(), int Function()>('rc_next_message_id');
      _initialized = true;
      return true;
    } catch (_) {
      _library = null;
      _pushFrame = null;
      _frameCount = null;
      _navReset = null;
      _navPush = null;
      _peerSeen = null;
      _peerClear = null;
      _nextMessageId = null;
      _initialized = true;
      return false;
    }
  }

  int pushFrame(List<int> frame) {
    if (!ensureInitialized() || _frameCount == null) return 0;
    final bytes = Uint8List.fromList(frame);
    if (bytes.isEmpty) return _frameCount!();
    final pointer = calloc<Uint8>(bytes.length);
    pointer.asTypedList(bytes.length).setRange(0, bytes.length, bytes);
    final result = _pushFrame!(pointer, bytes.length);
    calloc.free(pointer);
    return result;
  }

  int frameCount() => ensureInitialized() ? _frameCount!() : 0;

  double pushNavPosition(double x) {
    if (!ensureInitialized() || _navPush == null) return x;
    return _navPush!(x);
  }

  void resetNav() {
    if (ensureInitialized()) _navReset?.call();
  }

  bool isPeerNew(String host, int port) {
    if (!ensureInitialized() || _peerSeen == null) return true;
    final bytes = utf8.encode(host);
    final pointer = calloc<Uint8>(bytes.length);
    pointer.asTypedList(bytes.length).setRange(0, bytes.length, bytes);
    try {
      return _peerSeen!(pointer, bytes.length, port) == 1;
    } finally {
      calloc.free(pointer);
    }
  }

  void clearPeers() {
    if (ensureInitialized()) _peerClear?.call();
  }

  int nextNativeMessageId() =>
      ensureInitialized() ? (_nextMessageId?.call() ?? 0) : 0;
}
