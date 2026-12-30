import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../remote/screen_frame.dart';
import 'native_fallback.dart';

/// Rust 原生帧队列与分片重组 FFI 绑定。
///
/// Android 加载 Rust crate 产出的 `libremote_control_native.so`；
/// 原生库缺失或符号不可用时，所有帧方法返回 `null`，由上层保留 Dart 兜底实现。
class NativeFrameQueue {
  static const String _androidLibrary = 'libremote_control_native.so';

  DynamicLibrary? _library;
  int Function(Pointer<Uint8>, int, int)? _peerSeen;
  void Function()? _peerClear;
  int Function()? _nextMessageId;

  int Function(Pointer<Uint8>, int, int, int)? _pushFrameMeta;
  int Function()? _frameCount;
  void Function()? _clearFrameQueue;

  int Function(
          int, int, int, int, int, Pointer<Uint8>, int, Pointer<Uint8>, int)?
      _reassemblerAdd;
  int Function(Pointer<Uint64>, Pointer<Int32>, Pointer<Int32>, Pointer<Uint8>,
      int, Pointer<UintPtr>)? _reassemblerNext;
  int Function(Pointer<Uint8>, int)? _reassemblerDispatch;
  void Function()? _reassemblerReset;
  void Function(int)? _setCaptureActive;

  bool _initialized = false;
  bool _reportedUnavailable = false;

  /// 懒加载并兜底：Rust 库未随 APK 打包或符号缺失时，不让首页直接崩溃。
  bool ensureInitialized() {
    if (_initialized) return _library != null;
    try {
      if (!Platform.isAndroid) {
        return false;
      }
      _library = DynamicLibrary.open(_androidLibrary);
      _peerSeen = _library!.lookupFunction<
          Int32 Function(Pointer<Uint8>, IntPtr, Int32),
          int Function(Pointer<Uint8>, int, int)>('rc_peer_seen');
      _peerClear = _library!
          .lookupFunction<Void Function(), void Function()>('rc_peer_clear');
      _nextMessageId = _library!
          .lookupFunction<Int32 Function(), int Function()>(
              'rc_next_message_id');

      _pushFrameMeta = _library!.lookupFunction<
          Int32 Function(Pointer<Uint8>, IntPtr, Uint64, Uint64),
          int Function(Pointer<Uint8>, int, int, int)>('rc_push_frame_meta');
      _frameCount = _library!
          .lookupFunction<Int32 Function(), int Function()>('rc_frame_count');
      _clearFrameQueue = _library!
          .lookupFunction<Void Function(), void Function()>(
              'rc_frame_queue_clear');

      _reassemblerAdd = _library!.lookupFunction<
          Int32 Function(Uint64, Uint32, Uint32, Int32, Int32, Pointer<Uint8>,
              IntPtr, Pointer<Uint8>, IntPtr),
          int Function(int, int, int, int, int, Pointer<Uint8>, int,
              Pointer<Uint8>, int)>('rc_reassembler_add');
      _reassemblerNext = _library!.lookupFunction<
          Int32 Function(Pointer<Uint64>, Pointer<Int32>, Pointer<Int32>,
              Pointer<Uint8>, IntPtr, Pointer<UintPtr>),
          int Function(Pointer<Uint64>, Pointer<Int32>, Pointer<Int32>,
              Pointer<Uint8>, int, Pointer<UintPtr>)>('rc_reassembler_next');
      _reassemblerDispatch = _library!.lookupFunction<
          Int32 Function(Pointer<Uint8>, IntPtr),
          int Function(Pointer<Uint8>, int)>('rc_reassembler_dispatch');
      _reassemblerReset = _library!
          .lookupFunction<Void Function(), void Function()>(
              'rc_reassembler_reset');
      _setCaptureActive = _library!
          .lookupFunction<Void Function(Int32), void Function(int)>(
              'rc_set_capture_active');

      _initialized = true;
      return true;
    } catch (_) {
      _library = null;
      _peerSeen = null;
      _peerClear = null;
      _nextMessageId = null;
      _pushFrameMeta = null;
      _frameCount = null;
      _clearFrameQueue = null;
      _reassemblerAdd = null;
      _reassemblerNext = null;
      _reassemblerDispatch = null;
      _reassemblerReset = null;
      _setCaptureActive = null;
      _initialized = true;
      if (!_reportedUnavailable) {
        _reportedUnavailable = true;
        NativeFallback.report(
          '原生帧队列不可用',
          'Rust 原生帧队列未随应用打包，屏幕画面将走 Dart 兜底重组，体验可能下降。',
        );
      }
      return false;
    }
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

  /// 把完整帧压入原生有界队列；队列满时 Rust 丢弃最旧帧。原生不可用返回 `null`。
  int? enqueueFrame(ScreenFrame frame) {
    if (!ensureInitialized() || _pushFrameMeta == null) return null;
    final payload = frame.payload;
    final payloadPointer = calloc<Uint8>(payload.length);
    payloadPointer
        .asTypedList(payload.length)
        .setRange(0, payload.length, payload);
    try {
      return _pushFrameMeta!(
        payloadPointer,
        payload.length,
        frame.sequence,
        frame.timestamp.millisecondsSinceEpoch,
      );
    } finally {
      calloc.free(payloadPointer);
    }
  }

  /// 当前原生帧队列长度；原生不可用返回 0。
  int frameQueueCount() => ensureInitialized() ? (_frameCount?.call() ?? 0) : 0;

  /// 清空原生帧队列；原生不可用时为空操作。
  void clearFrameQueue() {
    if (ensureInitialized()) _clearFrameQueue?.call();
  }

  /// 停止采集或释放解码器后，让 Rust 侧直接丢弃迟到帧，避免旧画面积压。
  void setCaptureActive(bool active) {
    if (ensureInitialized()) _setCaptureActive?.call(active ? 1 : 0);
  }

  /// 交给 Rust 重组一片分片；完整帧返回 [ScreenFrame]，未补齐返回 `null`。
  /// 原生不可用时同样返回 `null`，由调用方走 Dart 重组兜底。
  ScreenFrame? reassemblePacket(ScreenFramePacket packet) {
    if (!ensureInitialized() ||
        _reassemblerAdd == null ||
        _reassemblerNext == null ||
        _reassemblerDispatch == null) {
      return null;
    }

    final codecBytes = utf8.encode(packet.codec.wireName);
    final payloadBytes = packet.payload;
    final codecPointer = calloc<Uint8>(codecBytes.length);
    codecPointer
        .asTypedList(codecBytes.length)
        .setRange(0, codecBytes.length, codecBytes);
    final payloadPointer = calloc<Uint8>(payloadBytes.length);
    payloadPointer
        .asTypedList(payloadBytes.length)
        .setRange(0, payloadBytes.length, payloadBytes);

    int addResult;
    try {
      addResult = _reassemblerAdd!(
        packet.sequence,
        packet.partIndex,
        packet.partCount,
        packet.width,
        packet.height,
        codecPointer,
        codecBytes.length,
        payloadPointer,
        payloadBytes.length,
      );
    } finally {
      calloc.free(codecPointer);
      calloc.free(payloadPointer);
    }
    if (addResult != 1) return null;

    final sequence = calloc<Uint64>();
    final width = calloc<Int32>();
    final height = calloc<Int32>();
    final outCodecPointer = calloc<Uint8>(16);
    final length = calloc<UintPtr>();
    final ready =
        _reassemblerNext!(sequence, width, height, outCodecPointer, 16, length);
    if (ready == 0) {
      _freeReassemblerOut(sequence, width, height, outCodecPointer, length);
      return null;
    }

    final outPayloadPointer = calloc<Uint8>(length.value);
    int dispatched;
    try {
      dispatched = _reassemblerDispatch!(outPayloadPointer, length.value);
      if (dispatched > 0) {
        final payload =
            Uint8List.fromList(outPayloadPointer.asTypedList(dispatched));
        final codecBytes = outCodecPointer
            .asTypedList(16)
            .takeWhile((byte) => byte != 0)
            .toList(growable: false);
        final frame = ScreenFrame(
          sequence: sequence.value,
          timestamp: DateTime.now(),
          width: width.value,
          height: height.value,
          codec: codecFromWire(
            utf8.decode(codecBytes, allowMalformed: true),
          ),
          payload: payload,
        );
        _freeReassemblerOut(sequence, width, height, outCodecPointer, length);
        return frame;
      }
    } finally {
      calloc.free(outPayloadPointer);
    }
    _freeReassemblerOut(sequence, width, height, outCodecPointer, length);
    return null;
  }

  /// 重置 Rust 分片重组缓冲；原生不可用时为空操作。
  void resetReassembler() {
    if (ensureInitialized()) _reassemblerReset?.call();
  }

  void _freeReassemblerOut(
    Pointer<Uint64> sequence,
    Pointer<Int32> width,
    Pointer<Int32> height,
    Pointer<Uint8> codec,
    Pointer<UintPtr> length,
  ) {
    calloc
      ..free(sequence)
      ..free(width)
      ..free(height)
      ..free(codec)
      ..free(length);
  }
}
