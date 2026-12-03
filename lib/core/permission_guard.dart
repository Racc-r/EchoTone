import 'package:permission_handler/permission_handler.dart';

class PermissionGuard {
  static const List<Permission> _discoveryPermissions = <Permission>[
    Permission.location,
    Permission.bluetoothConnect,
    Permission.bluetoothScan,
  ];

  Future<Map<Permission, PermissionStatus>> requestDiscovery() =>
      _discoveryPermissions.request();

  Future<Map<Permission, PermissionStatus>> requestNotifications() =>
      <Permission>[Permission.notification].request();

  Future<bool> checkDiscovery() async {
    final statuses = await Future.wait(
      _discoveryPermissions.map((permission) => permission.status),
    );
    return statuses.every(
      (status) => status.isGranted || status.isLimited,
    );
  }

  Future<bool> ensureDiscovery() async {
    if (await checkDiscovery()) return true;
    final statuses = await requestDiscovery();
    return _grantedAll(statuses);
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

  Future<void> openSettingsIfNeeded() => openAppSettings();

  bool _grantedAll(Map<Permission, PermissionStatus> statuses) {
    return statuses.values.every(
      (status) => status.isGranted || status.isLimited,
    );
  }
}
