import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';

/// 监听本机 IPv4 地址变化。Wi-Fi 漫游、DHCP 续期或网络切换后，
/// 局域网广播地址和本机端点需要尽快刷新，避免一直向旧地址发送发现包。
class LanNetworkMonitor {
  final void Function(List<String> addresses) onChanged;
  final Duration interval;

  Timer? _timer;
  List<String> _lastAddresses = const <String>[];
  bool _started = false;

  LanNetworkMonitor(
    this.onChanged, {
    this.interval = const Duration(seconds: 8),
  });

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
  static Future<List<String>> ipv4Addresses() async {
    final addresses = <String>[];
    try {
      final interfaces = await NetworkInterface.list();
      for (final interface in interfaces) {
        for (final address in interface.addresses) {
          if (address.type == InternetAddressType.IPv4 &&
              !address.isLoopback &&
              !addresses.contains(address.address)) {
            addresses.add(address.address);
          }
        }
      }
    } catch (_) {
      // 枚举失败时保留上一次地址；网络恢复后的下一轮检查会再次刷新。
    }
    return addresses;
  }
}
