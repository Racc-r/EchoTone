import 'package:flutter/services.dart';

import 'native_fallback.dart';

/// 控制 Android 前台服务生命周期。
///
/// 当前屏幕采集尚未接入 MediaProjection 令牌；服务启动入口先保留给后台分享会话使用。
class RemoteServiceController {
  RemoteServiceController._();

  static final RemoteServiceController instance = RemoteServiceController._();

  static const MethodChannel _channel = MethodChannel(
    'com.qikexing.echotone/service',
  );

  Future<void> start() => _invoke('startService');

  Future<void> stop() => _invoke('stopService');

  Future<void> _invoke(String method) async {
    try {
      await _channel.invokeMethod<void>(method);
    } catch (error) {
      if (NativeFallback.isMissingPlugin(error)) {
        NativeFallback.report(
          '后台服务通道不可用',
          '当前应用未接入原生前台服务，后台分享与控制会话可能无法保持运行。',
        );
      }
    }
  }
}
