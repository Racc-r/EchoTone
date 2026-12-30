import 'dart:async';

import 'package:flutter/foundation.dart';

import 'lan_addresses.dart';

/// 监听本机 IPv4 地址变化，网络切换后及时刷新发现包与端点。
class LanNetworkMonitor {
  LanNetworkMonitor(
    this.onChanged, {
    this.interval = const Duration(seconds: 5),
  });

  final void Function(List<String> addresses) onChanged;
  final Duration interval;

  Timer? _timer;
  List<String> _lastAddresses = const <String>[];
  bool _started = false;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _lastAddresses = await LanNetworkInfo.ipv4Addresses();
    _timer = Timer.periodic(interval, (_) => _check());
  }

  Future<void> _check() async {
    final current = await LanNetworkInfo.ipv4Addresses();
    if (listEquals(current, _lastAddresses)) return;
    _lastAddresses = current;
    onChanged(current);
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    _started = false;
  }
}

class LanNetworkInfo {
  static Future<List<String>> ipv4Addresses() =>
      LanAddressUtils.localIPv4Addresses();
}
