import 'dart:ui' as ui;

import 'package:flutter/material.dart';

/// Shows an in-app glass dialog with a blur-and-fade entrance.
///
/// The dialog is kept clear of the screen edges so the glass card does not
/// sit flush against the display border on phones.
Future<T?> showEchoGlassDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  String barrierLabel = '',
  bool barrierDismissible = false,
  EdgeInsets margin = const EdgeInsets.symmetric(horizontal: 24, vertical: 32),
}) {
  final disableAnimations =
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierLabel: barrierLabel,
    barrierColor: Colors.black.withValues(alpha: 0.35),
    transitionDuration:
        disableAnimations ? Duration.zero : const Duration(milliseconds: 300),
    pageBuilder: (context, animation, secondaryAnimation) {
      return SafeArea(
        minimum: margin,
        child: builder(context),
      );
    },
    transitionBuilder: (context, animation, secondaryAnimation, child) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      final faded = FadeTransition(
        opacity: curved,
        child: ScaleTransition(
          scale: Tween<double>(begin: 1.02, end: 1).animate(curved),
          child: child,
        ),
      );
      return AnimatedBuilder(
        animation: curved,
        child: faded,
        builder: (context, child) {
          final blur = (1 - curved.value) * 10;
          if (blur < 0.1) return child!;
          return ImageFiltered(
            imageFilter: ui.ImageFilter.blur(
              sigmaX: blur,
              sigmaY: blur,
              tileMode: ui.TileMode.decal,
            ),
            child: child!,
          );
        },
      );
    },
  );
}
