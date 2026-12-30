import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/bug_report.dart';
import '../core/native_frame_queue.dart';
import '../network/share_session.dart';
import 'screen_frame.dart';

/// 投屏采集、MediaCodec 编解码与 Flutter 纹理 Surface 的 Dart 侧状态桥。
class ScreenMediaController extends ChangeNotifier {
  static const MethodChannel _channel =
      MethodChannel('com.qikexing.echotone/screen_media');

  ShareSession? _session;
  bool _captureActive = false;
  Size? _captureSize;
  bool _decoderActive = false;
  int _frameCount = 0;
  int? _lastFrameBytes;
  int? _lastVideoSequence;
  int? _textureId;
  Future<void>? _decoderPreparation;
  int _decoderGeneration = 0;
  Future<void> _decodeChain = Future<void>.value();
  DateTime? _lastRemoteKeyframeRequest;
  DateTime? _lastLocalSyncRequest;
  final List<Uint8List> _codecConfigs = <Uint8List>[];
  final List<Uint8List> _remoteCodecConfigs = <Uint8List>[];
  String? _error;

  /// 已成功送入原生解码器的远端帧数。
  final ValueNotifier<int> decodedFrameCount = ValueNotifier<int>(0);
  final ValueNotifier<int?> textureIdNotifier = ValueNotifier<int?>(null);
  final ValueNotifier<Size?> videoSize = ValueNotifier<Size?>(null);
  final ValueNotifier<bool> remoteCaptureActive = ValueNotifier<bool>(false);
  final ValueNotifier<String?> captureStatus = ValueNotifier<String?>(null);

  final NativeFrameQueue _nativeQueue = NativeFrameQueue();

  void Function()? onLocalCaptureStopped;

  ScreenMediaController() {
    _channel.setMethodCallHandler(_handleNativeCall);
  }

  bool get captureActive => _captureActive;
  Size? get captureSize => _captureSize;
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

  Future<Size?> startCapture({
    required int width,
    required int height,
    required int fps,
    required int bitrate,
  }) async {
    if (!Platform.isAndroid) return null;
    _error = null;
    try {
      final result = await _channel.invokeMethod<Map<dynamic, dynamic>>(
        'startCapture',
        <String, dynamic>{
          'width': width,
          'height': height,
          'fps': fps,
          'bitrate': bitrate,
        },
      );
      final actualWidth = (result?['width'] as num?)?.toInt() ?? width;
      final actualHeight = (result?['height'] as num?)?.toInt() ?? height;
      _captureActive = true;
      _captureSize = Size(actualWidth.toDouble(), actualHeight.toDouble());
      captureStatus.value = null;
      _nativeQueue.setCaptureActive(true);
      return _captureSize;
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
    _captureSize = null;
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
  }) {
    if (!Platform.isAndroid) return Future<void>.value();
    if (_decoderActive &&
        videoSize.value?.width == width.toDouble() &&
        videoSize.value?.height == height.toDouble()) {
      return Future<void>.value();
    }
    final preparation = _decoderPreparation;
    if (preparation != null) return preparation;
    final future = _prepareDecoder(width: width, height: height);
    _decoderPreparation = future;
    future.whenComplete(() => _decoderPreparation = null);
    return future;
  }

  Future<void> _prepareDecoder({
    required int width,
    required int height,
  }) async {
    var generation = ++_decoderGeneration;
    _error = null;
    try {
      if (_decoderActive) {
        await releaseDecoder();
        generation = _decoderGeneration;
      }
      await createDecoderTexture();
      if (generation != _decoderGeneration) return;
      await _channel.invokeMethod<void>('prepareDecoder', <String, dynamic>{
        'width': width,
        'height': height,
      });
      if (generation != _decoderGeneration) return;
      _decoderActive = true;
      videoSize.value = Size(width.toDouble(), height.toDouble());
      _nativeQueue.setCaptureActive(true);
    } catch (error) {
      _error = error.toString();
      _decoderActive = false;
      rethrow;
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

  Future<void> decodeFrame(ScreenFrame frame) {
    if (!Platform.isAndroid) return Future<void>.value();
    final task = _decodeChain.then((_) => _decodeFrame(frame));
    _decodeChain = task.catchError((Object error) {
      BugReportController.instance.log('屏幕帧解码队列异常：$error');
    });
    return task;
  }

  Future<void> _decodeFrame(ScreenFrame frame) async {
    if (frame.codecConfig) {
      final config = Uint8List.fromList(frame.payload);
      final duplicated =
          _remoteCodecConfigs.any((existing) => listEquals(existing, config));
      if (!duplicated) {
        _remoteCodecConfigs.add(config);
        if (_remoteCodecConfigs.length > 2) {
          _remoteCodecConfigs.removeRange(0, _remoteCodecConfigs.length - 2);
        }
      }
    }
    if (!frame.codecConfig && frame.sequence >= 0) {
      final previousSequence = _lastVideoSequence;
      if (previousSequence != null && frame.sequence > previousSequence + 1) {
        BugReportController.instance.log(
          '检测到投屏帧序号缺口：$previousSequence -> ${frame.sequence}，'
          '丢弃缺口后的 P 帧并等待 IDR',
        );
        await markDecoderWaitingForKeyFrame();
        requestRemoteKeyFrame();
      }
      _lastVideoSequence = frame.sequence;
    }
    var decoderPrepared = false;
    if (!_decoderActive) {
      if (frame.width <= 0 || frame.height <= 0) return;
      await prepareDecoder(width: frame.width, height: frame.height);
      decoderPrepared = true;
    }
    if (!_decoderActive) return;
    if (decoderPrepared) {
      await _flushRemoteCodecConfigs();
      if (frame.codecConfig) return;
    }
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
        'codecConfig': frame.codecConfig,
        'payload': base64Encode(frame.payload),
      });
      if (!frame.codecConfig) decodedFrameCount.value += 1;
      reportFrame(frame.payload.length);
    } catch (error) {
      BugReportController.instance.log('屏幕帧解码失败：$error');
      requestRemoteKeyFrame();
    }
  }

  Future<void> _flushRemoteCodecConfigs() async {
    for (final config in List<Uint8List>.from(_remoteCodecConfigs)) {
      if (config.isEmpty) continue;
      await _channel.invokeMethod<void>('decodeFrame', <String, dynamic>{
        'codecConfig': true,
        'payload': base64Encode(config),
      });
    }
  }

  Future<bool> sendCachedCodecConfig() async {
    final session = _session;
    if (_codecConfigs.isEmpty || session == null) return false;
    for (final config in List<Uint8List>.from(_codecConfigs)) {
      if (config.isEmpty) continue;
      await session.sendScreenFrame(
        ScreenFrame(
          sequence: -1,
          timestamp: DateTime.now(),
          width: _captureSize?.width.round() ?? 0,
          height: _captureSize?.height.round() ?? 0,
          codec: ScreenCodec.h264,
          payload: Uint8List.fromList(config),
          codecConfig: true,
        ),
      );
    }
    return true;
  }

  Future<void> requestSyncFrame() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('requestSyncFrame');
    } catch (error) {
      BugReportController.instance.log('请求本机屏幕关键帧失败：$error');
    }
  }

  Future<void> markDecoderWaitingForKeyFrame() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<bool>('markDecoderWaitingForKeyFrame');
    } catch (error) {
      BugReportController.instance.log('通知解码器等待关键帧失败：$error');
    }
  }

  Future<void> requestLocalSyncFrame() async {
    final now = DateTime.now();
    final last = _lastLocalSyncRequest;
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 700)) {
      return;
    }
    _lastLocalSyncRequest = now;
    await requestSyncFrame();
  }

  void requestRemoteKeyFrame() {
    final now = DateTime.now();
    final last = _lastRemoteKeyframeRequest;
    if (last != null &&
        now.difference(last) < const Duration(milliseconds: 700)) {
      return;
    }
    _lastRemoteKeyframeRequest = now;
    _session?.sendScreenKeyframeRequest();
  }

  Future<void> releaseDecoder() async {
    if (!Platform.isAndroid) return;
    _decoderGeneration++;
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

  Future<void> markRemoteCaptureStopped([String reason = '']) async {
    remoteCaptureActive.value = false;
    captureStatus.value = reason.trim().isEmpty
        ? '被控端已停止屏幕采集，无法继续接收画面或操控'
        : reason;
    _remoteCodecConfigs.clear();
    _lastVideoSequence = null;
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

  void handleEncoderFrame({
    required String payload,
    required int width,
    required int height,
    required int sequence,
    bool codecConfig = false,
  }) {
    final bytes = base64Decode(payload);
    if (codecConfig) {
      final config = Uint8List.fromList(bytes);
      final duplicated =
          _codecConfigs.any((existing) => listEquals(existing, config));
      if (!duplicated) _codecConfigs.add(config);
    }
    final frame = ScreenFrame(
      sequence: sequence,
      timestamp: DateTime.now(),
      width: width,
      height: height,
      codec: ScreenCodec.h264,
      payload: Uint8List.fromList(bytes),
      codecConfig: codecConfig,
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
    _codecConfigs.clear();
    _remoteCodecConfigs.clear();
    _lastVideoSequence = null;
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
        codecConfig: arguments['codecConfig'] == true,
      );
    } else if (call.method == 'onCaptureStopped') {
      _captureActive = false;
      captureStatus.value = '屏幕采集已停止';
      _nativeQueue.setCaptureActive(false);
      _nativeQueue.clearFrameQueue();
      notifyListeners();
      onLocalCaptureStopped?.call();
    } else if (call.method == 'onDecoderInputDropped') {
      requestRemoteKeyFrame();
    } else if (call.method == 'onDecoderOutputFormatChanged') {
      final arguments = call.arguments as Map<dynamic, dynamic>;
      final width = (arguments['width'] as num?)?.toInt() ?? 0;
      final height = (arguments['height'] as num?)?.toInt() ?? 0;
      if (width > 0 && height > 0) {
        videoSize.value = Size(width.toDouble(), height.toDouble());
        BugReportController.instance.log(
          '屏幕解码器实际输出格式：${width}x$height',
        );
      }
    }
    return null;
  }
}
