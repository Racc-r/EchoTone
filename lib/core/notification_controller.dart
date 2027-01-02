import 'package:flutter/services.dart';

import 'native_fallback.dart';

/// 分享消息的本地系统通知。
class NotificationController {
  NotificationController._();

  static final NotificationController instance = NotificationController._();

  static const MethodChannel _channel =
      MethodChannel('com.qikexing.echotone/notification');

  /// 原生系统通知点击后回传的路由路径。
  static Function(String routePath)? onOpenRoute;

  Future<void> showShareMessage({
    required String peer,
    required String preview,
  }) async {
    try {
      await _channel.invokeMethod<void>('showShareMessage', <String, Object?>{
        'peer': peer,
        'preview': preview,
      });
    } catch (error) {
      if (!NativeFallback.isMissingPlugin(error)) return;
      NativeFallback.report(
        '通知通道不可用',
        '当前应用未接入原生通知服务，后台收到分享消息时可能无法推送通知。',
      );
    }
  }

  Future<bool> getInitialOpenShare() async {
    try {
      return await _channel.invokeMethod<bool>('initialOpenShare') ?? false;
    } catch (_) {
      return false;
    }
  }

  /// 显示一条系统通知（软件内系统通知对应的手机系统提醒）。
  Future<void> showSystemNotification({
    required String id,
    required String title,
    required String body,
    required String routePath,
  }) async {
    try {
      await _channel.invokeMethod<void>('showSystemNotification', <String, Object?>{
        'id': id,
        'title': title,
        'body': body,
        'routePath': routePath,
      });
    } catch (error) {
      if (!NativeFallback.isMissingPlugin(error)) return;
      NativeFallback.report(
        '系统通知通道不可用',
        '当前应用未接入原生系统通知服务，后台发布通知时可能无法显示系统提醒。',
      );
    }
  }

  /// 应用启动时读取通知点击带来的路由；读取后清空，避免重复跳转。
  Future<String?> consumeInitialOpenRoute() async {
    try {
      return await _channel.invokeMethod<String>('consumeOpenRoute');
    } catch (_) {
      return null;
    }
  }

  /// 注册系统通知点击回调；应用运行中点击通知时由原生通道推送。
  Future<void> installRouteHandler() async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onOpenRoute') {
        final route = call.arguments as String?;
        if (route != null && route.isNotEmpty) {
          onOpenRoute?.call(route);
        }
      }
      return null;
    });
    final initialRoute = await consumeInitialOpenRoute();
    if (initialRoute != null && initialRoute.isNotEmpty) {
      onOpenRoute?.call(initialRoute);
    }
  }
}
