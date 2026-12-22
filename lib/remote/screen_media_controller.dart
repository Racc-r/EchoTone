import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' show Size;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/bug_report.dart';
import '../core/native_frame_queue.dart';
import '../network/share_session.dart';
import 'screen_frame.dart';

/// 投屏采集、MediaCodec 编解码与 Flutter 纹理 Surface 的 Dart 侧状态桥。
///
/// 原生侧持有编码器、解码器、VirtualDisplay 与解码 Surface；这里保存生命周期状态、
/// 纹理 ID、帧计数，并把编码器输出帧转发给已认证的局域网分享会话。
class ScreenMediaController extends ChangeNotifier {
  static const MethodChannel _channel = MethodChannel(
    'com.qikexing.echotone/screen_media',
  );

  ShareSession? _session;
  bool _captureActive = false;
  bool _decoderActive = false;
  int _frameCount = 0;
  int? _lastFrameBytes;
  int? _textureId;
  bool _preparingDecoder = false;
  String? _error;

  /// 已成功送入原生解码器的远端帧数。仅驱动预览占位切换，避免每帧重建整页。
  final ValueNotifier<int> decodedFrameCount = ValueNotifier<int>(0);

  /// 解码器纹理变化；独立于逐帧计数，避免画面页因每帧计数重建。
  final ValueNotifier<int?> textureIdNotifier = ValueNotifier<int?>(null);

  /// 最近一帧的真实分辨率，用于画面按原始比例自适应。
  final ValueNotifier<Size?> videoSize = ValueNotifier<Size?>(null);

  /// 被控端是否仍在采集/推流。被控端主动停止时置为 false。
  final ValueNotifier<bool> remoteCaptureActive = ValueNotifier<bool>(false);

  /// 停止采集、解码失败等需要在画面页展示的状态。
  final ValueNotifier<String?> captureStatus = ValueNotifier<String?>(null);

  final NativeFrameQueue _nativeQueue = NativeFrameQueue();

  /// 原生 MediaProjection 被系统/用户停止时回调；Dart 侧据此通知主控端。
  void Function()? onLocalCaptureStopped;

  ScreenMediaController() {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  bool get captureActive => _captureActive;
  bool get decoderActive => _decoderActive;
  int get frameCount => _frameCount;
  int? get lastFrameBytes => _lastFrameBytes;
  int? get textureId => _textureId;
  String? get error => _error;

  void attachSession(ShareSession? session) {
    _session = session;
  }

  Future<bool> requestProjection() async {
    if (!Platform.isAndroid) return false;
    _error = null;
    try {
      final granted =
          await _channel.invokeMethod<bool>('requestProjection') ?? false;
      if (!granted) {
        _error = null;
        notifyListeners();
      }
      return granted;
    } catch (error) {
      _error = error.toString();
      notifyListeners();
      rethrow;
    }
  }

  Future<void> startCapture({
    required int width,
    required int height,
    required int fps,
    required int bitrate,
  }) async {
    if (!Platform.isAndroid) return;
    _error = null;
    try {
      await _channel.invokeMethod<void>('startCapture', <String, dynamic>{
        'width': width,
        'height': height,
        'fps': fps,
        'bitrate': bitrate,
      });
      _captureActive = true;
      captureStatus.value = null;
      _nativeQueue.setCaptureActive(true);
    } catch (error) {
      _error = error.toString();
      _captureActive = false;
      notifyListeners();
      rethrow;
    }
  }

  Future<void> stopCapture() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stopCapture');
    } catch (error) {
      _error = error.toString();
    }
    _captureActive = false;
    captureStatus.value = '屏幕采集已停止';
    _nativeQueue.setCaptureActive(false);
    _nativeQueue.clearFrameQueue();
    notifyListeners();
  }

  Future<int?> createDecoderTexture() async {
    if (!Platform.isAndroid) return null;
    final textureId = await _channel.invokeMethod<int>('createDecoderTexture');
    _textureId = textureId;
    textureIdNotifier.value = textureId;
    notifyListeners();
    return textureId;
  }

  Future<void> prepareDecoder({
    required int width,
    required int height,
  }) async {
    if (!Platform.isAndroid || _decoderActive || _preparingDecoder) return;
    _error = null;
    _preparingDecoder = true;
    try {
      await createDecoderTexture();
      await _channel.invokeMethod<void>('prepareDecoder', <String, dynamic>{
        'width': width,
        'height': height,
      });
      _decoderActive = true;
      videoSize.value = Size(width.toDouble(), height.toDouble());
      _nativeQueue.setCaptureActive(true);
    } catch (error) {
      _error = error.toString();
      _decoderActive = false;
    } finally {
      _preparingDecoder = false;
    }
    notifyListeners();
  }

  Future<void> toggleDecoder({required int width, required int height}) async {
    if (_decoderActive) {
      await releaseDecoder();
    } else {
      await prepareDecoder(width: width, height: height);
    }
  }

  Future<void> decodeFrame(ScreenFrame frame) async {
    if (!Platform.isAndroid || !_decoderActive) return;
    if (frame.width > 0 &&
        frame.height > 0 &&
        videoSize.value?.width != frame.width.toDouble()) {
      videoSize.value = Size(frame.width.toDouble(), frame.height.toDouble());
    }
    remoteCaptureActive.value = true;
    captureStatus.value = null;
    try {
      await _channel.invokeMethod<void>('decodeFrame', <String, dynamic>{
        'sequence': frame.sequence,
        'width': frame.width,
        'height': frame.height,
        'codec': frame.codec.wireName,
        'payload': base64Encode(frame.payload),
      });
      decodedFrameCount.value += 1;
      reportFrame(frame.payload.length);
    } catch (error) {
      // 单帧解码失败不能中断 Socket 收帧循环；下一帧仍可继续送入解码器。
      BugReportController.instance.log('屏幕帧解码失败：$error');
    }
  }

  Future<void> releaseDecoder() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('releaseDecoder');
    } catch (error) {
      _error = error.toString();
    }
    _decoderActive = false;
    _textureId = null;
    textureIdNotifier.value = null;
    decodedFrameCount.value = 0;
    _nativeQueue.setCaptureActive(false);
    _nativeQueue.clearFrameQueue();
    notifyListeners();
  }

  /// 主控端收到被控端“停止屏幕采集”状态：立即停止解码、清空积压帧，
  /// 并把画面状态切为不可操控。
  Future<void> markRemoteCaptureStopped([String reason = '']) async {
    remoteCaptureActive.value = false;
    captureStatus.value = reason.trim().isEmpty
        ? '被控端已停止屏幕采集，无法继续接收画面或操控'
        : reason;
    _nativeQueue.setCaptureActive(false);
    _nativeQueue.clearFrameQueue();
    await releaseDecoder();
  }

  void markRemoteCaptureStarted() {
    remoteCaptureActive.value = true;
    captureStatus.value = null;
  }

  @override
  void dispose() {
    decodedFrameCount.dispose();
    textureIdNotifier.dispose();
    videoSize.dispose();
    remoteCaptureActive.dispose();
    captureStatus.dispose();
    super.dispose();
  }

  /// 原生编码器输出帧回调；Base64 解码后交给现有已认证 Socket 会话发送。
  void handleEncoderFrame({
    required String payload,
    required int width,
    required int height,
    required int sequence,
  }) {
    final bytes = base64Decode(payload);
    final frame = ScreenFrame(
      sequence: sequence,
      timestamp: DateTime.now(),
      width: width,
      height: height,
      codec: ScreenCodec.h264,
      payload: Uint8List.fromList(bytes),
    );
    unawaited(_session?.sendScreenFrame(frame));
    reportFrame(bytes.length);
  }

  void reportFrame(int bytes) {
    _frameCount++;
    _lastFrameBytes = bytes;
    notifyListeners();
  }

  void reset() {
    _captureActive = false;
    _decoderActive = false;
    _frameCount = 0;
    _lastFrameBytes = null;
    _textureId = null;
    textureIdNotifier.value = null;
    videoSize.value = null;
    remoteCaptureActive.value = false;
    captureStatus.value = null;
    decodedFrameCount.value = 0;
    _error = null;
    _nativeQueue.setCaptureActive(false);
    _nativeQueue.clearFrameQueue();
    notifyListeners();
  }

  Future<dynamic> _handleNativeCall(MethodCall call) async {
    if (call.method == 'onEncoderFrame') {
      final arguments = call.arguments as Map<dynamic, dynamic>;
      handleEncoderFrame(
        payload: arguments['payload'] as String,
        width: arguments['width'] as int,
        height: arguments['height'] as int,
        sequence: arguments['sequence'] as int,
      );
    } else if (call.method == 'onCaptureStopped') {
      _captureActive = false;
      captureStatus.value = '屏幕采集已停止';
      _nativeQueue.setCaptureActive(false);
      _nativeQueue.clearFrameQueue();
      notifyListeners();
      onLocalCaptureStopped?.call();
    }
    return null;
  }
}
