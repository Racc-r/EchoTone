import 'dart:io';

import 'package:flutter/services.dart';

class WifiMulticastController {
  WifiMulticastController._();

  static final WifiMulticastController instance = WifiMulticastController._();

  static const MethodChannel _channel =
      MethodChannel('com.example.remotecontrol/wifi_multicast');

  bool _held = false;

  Future<void> acquire() async {
    if (!Platform.isAndroid || _held) return;
    try {
      await _channel.invokeMethod<void>('acquire');
      _held = true;
    } catch (_) {}
  }

  Future<void> release() async {
    if (!Platform.isAndroid || !_held) return;
    await _channel.invokeMethod<void>('release');
    _held = false;
  }
}
