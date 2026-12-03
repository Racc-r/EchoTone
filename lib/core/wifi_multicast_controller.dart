import 'dart:io';

import 'package:flutter/services.dart';

/// 持有 Android Wi-Fi 组播锁，保证局域网 UDP 发现包在息屏或电源优化下仍能被接收。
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
    } catch (_) {
      // 组播锁不可用时不阻断普通 UDP 发现流程。
    }
  }

  Future<void> release() async {
    if (!Platform.isAndroid || !_held) return;
    await _channel.invokeMethod<void>('release');
    _held = false;
  }
}
