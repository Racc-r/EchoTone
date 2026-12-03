import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// 投屏编码、采集与解码器的 Dart 侧状态桥。
///
/// 真实 MediaCodec 实例、VirtualDisplay 和解码 Surface 在 Android 原生侧维护；
/// 这里只保存生命周期状态、最近一帧尺寸与错误信息，供控制页展示与后续调试。
class ScreenMediaController extends ChangeNotifier {
  static const MethodChannel _channel = MethodChannel(
    'com.example.remotecontrol/screen_media',
  );

  bool _captureActive = false;
  bool _decoderActive = false;
  int _frameCount = 0;
  int? _lastFrameBytes;
  String? _error;

  bool get captureActive => _captureActive;
  bool get decoderActive => _decoderActive;
  int get frameCount => _frameCount;
  int? get lastFrameBytes => _lastFrameBytes;
  String? get error => _error;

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
    } catch (error) {
      _error = error.toString();
      _captureActive = false;
    }
    notifyListeners();
  }

  Future<void> stopCapture() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stopCapture');
    } catch (error) {
      _error = error.toString();
    }
    _captureActive = false;
    notifyListeners();
  }

  Future<void> prepareDecoder({
    required int width,
    required int height,
  }) async {
    if (!Platform.isAndroid) return;
    _error = null;
    try {
      await _channel.invokeMethod<void>('prepareDecoder', <String, dynamic>{
        'width': width,
        'height': height,
      });
      _decoderActive = true;
    } catch (error) {
      _error = error.toString();
      _decoderActive = false;
    }
    notifyListeners();
  }

  Future<void> releaseDecoder() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('releaseDecoder');
    } catch (error) {
      _error = error.toString();
    }
    _decoderActive = false;
    notifyListeners();
  }

  /// 原生解码器回调每帧尺寸时更新计数；未接入纹理渲染前先记录码流统计。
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
    _error = null;
    notifyListeners();
  }
}
