import 'package:flutter/widgets.dart';

/// Selects the Liquid Glass UI or the normal Miuix design.
///
/// Enabled only for Xiaomi/HyperOS devices except the Zircon test model; all
/// other devices use the normal design.
class EchoGlassUiScope extends InheritedWidget {
  const EchoGlassUiScope({
    super.key,
    required this.enabled,
    required super.child,
  });

  final bool enabled;

  static bool of(BuildContext context) {
    return context
            .dependOnInheritedWidgetOfExactType<EchoGlassUiScope>()
            ?.enabled ??
        false;
  }

  @override
  bool updateShouldNotify(EchoGlassUiScope oldWidget) =>
      oldWidget.enabled != enabled;
}
