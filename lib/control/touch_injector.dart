import 'dart:io';

class TouchInjector {
  bool hasSystemSigningPermission() => Platform.isAndroid;

  void injectTap(double x, double y) {}

  void injectMove(double x, double y) {}
}
