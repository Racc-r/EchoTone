import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'device_info.dart';

/// 按业务场景拆分权限申请。
///
/// 发现设备所需的定位、蓝牙权限只在用户进入配对/分享操作时申请；
/// 通知权限只在需要后台分享状态提示时申请，避免启动时一揽子弹窗。
class PermissionGuard {
  static const List<Permission> _discoveryPermissions = <Permission>[
    Permission.location,
    Permission.nearbyWifiDevices,
    Permission.bluetoothConnect,
    Permission.bluetoothScan,
  ];

  static const MethodChannel _localNetworkChannel = MethodChannel(
    'com.qikexing.echotone/local_network',
  );

  static Future<void>? _requestQueue;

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

  int? _androidSdkInt;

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

  /// Android 17（API 37）起才强制使用 ACCESS_LOCAL_NETWORK。旧系统上该权限
  /// 不存在，且 targetSdk 37 的应用在旧系统仍由 INTERNET 隐式获得局域网访问。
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
    final permissionsReady = statuses.every(
      (status) => status.isGranted || status.isLimited,
    );
    return permissionsReady && await _localNetworkGranted();
  }

  Future<bool> ensureDiscovery() async {
    final localNetworkGranted = await ensureLocalNetwork();
    if (!localNetworkGranted) return false;
    final statuses = await requestDiscovery();
    if (!_grantedAll(statuses)) return false;
    return checkDiscovery();
  }

  Future<bool> checkNotifications() async {
    final status = await Permission.notification.status;
    return status.isGranted || status.isLimited;
  }

  Future<bool> ensureNotifications() async {
    if (await checkNotifications()) return true;
    final statuses = await requestNotifications();
    return _grantedAll(statuses);
  }

  /// 仅 Android 9 及以下写入公共 Download 目录时需要；Android 10+
  /// 通过 MediaStore 写入，不申请存储权限。
  Future<bool> ensureStorage() async {
    if (!Platform.isAndroid) return true;
    final status = await Permission.storage.status;
    if (status.isGranted || status.isLimited) return true;
    final requested = await Permission.storage.request();
    return requested.isGranted || requested.isLimited;
  }

  Future<void> openSettingsIfNeeded() => openAppSettings();

  bool _grantedAll(Map<Permission, PermissionStatus> statuses) {
    return statuses.values.every(
      (status) => status.isGranted || status.isLimited,
    );
  }
}
