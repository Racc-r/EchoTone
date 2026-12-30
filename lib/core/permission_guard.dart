import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'device_info.dart';

/// 按业务场景拆分权限申请。
class PermissionGuard {
  static const List<Permission> _discoveryPermissions = <Permission>[
    Permission.location,
    Permission.nearbyWifiDevices,
    Permission.bluetoothConnect,
    Permission.bluetoothScan,
  ];

  static const MethodChannel _localNetworkChannel =
      MethodChannel('com.qikexing.echotone/local_network');

  static Future<void>? _requestQueue;
  int? _androidSdkInt;

  Future<T> _serialize<T>(Future<T> Function() action) {
    final previous = _requestQueue;
    final next = previous == null ? action() : previous.then((_) => action());
    _requestQueue = next.then((_) {}, onError: (_) {});
    return next;
  }

  Future<Map<Permission, PermissionStatus>> requestDiscovery() =>
      _serialize(() => _discoveryPermissions.request());

  Future<Map<Permission, PermissionStatus>> requestNotifications() =>
      _serialize(() => <Permission>[Permission.notification].request());

  Future<int> _androidSdkVersion() async {
    if (!Platform.isAndroid) return 0;
    final cached = _androidSdkInt;
    if (cached != null) return cached;
    try {
      final info = await DeviceInfoController.instance.getPlatformInfo();
      _androidSdkInt = info.sdkInt;
      return info.sdkInt;
    } catch (_) {
      _androidSdkInt = 0;
      return 0;
    }
  }

  Future<bool> get _localNetworkRequired async =>
      Platform.isAndroid && await _androidSdkVersion() >= 37;

  Future<bool> isLocalNetworkGranted() async {
    if (!await _localNetworkRequired) return true;
    try {
      return await _localNetworkChannel.invokeMethod<bool>('checkPermission') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> _localNetworkGranted() => isLocalNetworkGranted();

  Future<bool> ensureLocalNetwork() async {
    if (!await _localNetworkRequired) return true;
    if (await _localNetworkGranted()) return true;
    try {
      return await _localNetworkChannel
              .invokeMethod<bool>('requestPermission') ??
          false;
    } catch (_) {
      return false;
    }
  }

  Future<bool> checkDiscovery() async {
    final statuses = await Future.wait(
      _discoveryPermissions.map((permission) => permission.status),
    );
    final granted = statuses.every(_isUsable);
    return granted && await _localNetworkGranted();
  }

  Future<bool> ensureDiscovery() async {
    if (!await ensureLocalNetwork()) return false;
    final statuses = await requestDiscovery();
    if (!_grantedAll(statuses)) return false;
    return checkDiscovery();
  }

  Future<bool> checkNotifications() async {
    return _isUsable(await Permission.notification.status);
  }

  Future<bool> ensureNotifications() async {
    if (await checkNotifications()) return true;
    return _grantedAll(await requestNotifications());
  }

  Future<bool> ensureStorage() async {
    if (!Platform.isAndroid) return true;
    final status = await Permission.storage.status;
    if (_isUsable(status)) return true;
    return _isUsable(await Permission.storage.request());
  }

  Future<void> openSettingsIfNeeded() => openAppSettings();

  bool _isUsable(PermissionStatus status) =>
      status.isGranted || status.isLimited;

  bool _grantedAll(Map<Permission, PermissionStatus> statuses) =>
      statuses.values.every(_isUsable);
}
