import 'package:flutter/services.dart';

class RemoteServiceController {
  RemoteServiceController._();

  static final RemoteServiceController instance = RemoteServiceController._();

  static const MethodChannel _channel = MethodChannel(
    'com.example.remotecontrol/service',
  );

  Future<void> start() => _channel.invokeMethod<void>('startService');

  Future<void> stop() => _channel.invokeMethod<void>('stopService');
}
