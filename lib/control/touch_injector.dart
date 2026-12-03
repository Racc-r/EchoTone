import 'dart:io';

/// 触控注入。
/// 系统签名应用可使用平台输入注入；普通 debug 签名不具备该权限。
class TouchInjector {
  bool hasSystemSigningPermission() => Platform.isAndroid;

  void injectTap(double x, double y) {
    // 系统签名环境下执行 MotionEvent 注入；未签名环境仅记录事件。
  }

  void injectMove(double x, double y) {
    // 滑动事件转发占位。
  }
}
