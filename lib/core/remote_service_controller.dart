import 'package:flutter/services.dart';

/// 控制 Android 前台服务生命周期。
///
/// 当前屏幕采集尚未接入 MediaProjection 令牌；服务启动入口先保留给后台分享会话使用。
class RemoteServiceController {
  RemoteServiceController._();

  static final RemoteServiceController instance = RemoteServiceController._();

  static const MethodChannel _channel = MethodChannel(
    'com.example.remotecontrol/service',
  );

  Future<void> start() => _channel.invokeMethod<void>('startService');

  Future<void> stop() => _channel.invokeMethod<void>('stopService');
}
