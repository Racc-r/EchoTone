import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import 'echo_ui.dart';

/// Captures a low-resolution snapshot of the current page for the blurred
/// transition backdrop. Rendering from a cached thumbnail avoids a live
/// full-screen BackdropFilter.
Future<ui.Image?> captureEchoRouteSnapshot(
  GlobalKey key, {
  double targetWidth = 420,
  double blurSigma = 5,
}) async {
  final boundary = key.currentContext?.findRenderObject();
  if (boundary is! RenderRepaintBoundary) return null;
  final width = boundary.size.width;
  if (width <= 0) return null;
  final ratio = (targetWidth / width).clamp(0.05, 1.0);
  ui.Image? raw;
  try {
    raw = await boundary.toImage(pixelRatio: ratio);
  } catch (_) {
    return null;
  }
  // Pre-blur the tiny snapshot once so the transition never runs a
  // full-screen ImageFiltered/BackdropFilter per frame.
  try {
    final recorder = ui.PictureRecorder();
    final canvas = ui.Canvas(recorder);
    canvas.drawImage(
      raw,
      ui.Offset.zero,
      ui.Paint()
        ..imageFilter = ui.ImageFilter.blur(
          sigmaX: blurSigma,
          sigmaY: blurSigma,
          tileMode: ui.TileMode.clamp,
        ),
    );
    final picture = recorder.endRecording();
    final blurred = await picture.toImage(raw.width, raw.height);
    picture.dispose();
    raw.dispose();
    return blurred;
  } catch (_) {
    return raw;
  }
}

/// Expands the account-login page from the login button.
///
/// The rounded button rect grows into the full screen while the page content
/// scales up in lockstep with it. A cached thumbnail provides the blurred
/// backdrop; the live page stays intact so its glass cards keep rendering.
class EchoExpandPageRoute<T> extends PageRouteBuilder<T> {
  EchoExpandPageRoute({
    required WidgetBuilder builder,
    this.fromRect,
    this.backgroundImage,
    this.startRadius = EchoUiSpec.cardCornerRadius,
    super.settings,
  }) : super(
          opaque: backgroundImage != null,
          transitionDuration: const Duration(milliseconds: 480),
          reverseTransitionDuration: const Duration(milliseconds: 420),
          pageBuilder: (context, animation, secondaryAnimation) =>
              builder(context),
          transitionsBuilder: (context, animation, secondaryAnimation, child) {
            final curved = CurvedAnimation(
              parent: animation,
              curve: const _IosSpringCurve(),
              reverseCurve: const _IosSpringCurve(
                response: 0.38,
                dampingRatio: 0.9,
                duration: 0.42,
              ),
            );
            final screen = MediaQuery.sizeOf(context);
            final end = Offset.zero & screen;
            final start = fromRect ??
                Rect.fromCenter(
                  center: screen.center(Offset.zero),
                  width: 160,
                  height: 90,
                );
            final startScale = (start.width / screen.width).clamp(0.82, 1.0);

            return AnimatedBuilder(
              animation: curved,
              child: child,
              builder: (context, child) {
                final t = curved.value;
                final progress = t.clamp(0.0, 1.0);
                final rect = Rect.lerp(start, end, t)!;
                final radius = ui.lerpDouble(
                  startRadius,
                  0,
                  Curves.easeInCubic.transform(progress),
                )!;
                final scale = ui.lerpDouble(startScale, 1, t)!;
                final offset = rect.center - screen.center(Offset.zero);
                final dim = 0.16 * Curves.easeOutCubic.transform(progress);

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    if (backgroundImage != null)
                      RawImage(
                        image: backgroundImage,
                        fit: BoxFit.cover,
                        filterQuality: FilterQuality.low,
                      )
                    else
                      const ColoredBox(color: Colors.transparent),
                    ColoredBox(
                      color: Colors.black.withValues(alpha: dim),
                    ),
                    if (t >= 0.999)
                      child!
                    else
                      ClipPath(
                        clipper: _ExpandingPageClipper(
                          rect: rect,
                          radius: radius,
                        ),
                        child: Transform.translate(
                          offset: offset,
                          child: Transform.scale(
                            scale: scale,
                            alignment: Alignment.center,
                            child: RepaintBoundary(child: child),
                          ),
                        ),
                      ),
                    Positioned.fromRect(
                      rect: rect,
                      child: IgnorePointer(
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(radius),
                            boxShadow: t < 0.98
                                ? [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.18 * (1 - t),
                                      ),
                                      blurRadius: 24,
                                      offset: const Offset(0, 8),
                                    ),
                                  ]
                                : null,
                          ),
                        ),
                      ),
                    ),
                  ],
                );
              },
            );
          },
        );

  final Rect? fromRect;
  final ui.Image? backgroundImage;
  final double startRadius;

  @override
  void dispose() {
    backgroundImage?.dispose();
    super.dispose();
  }
}

class _ExpandingPageClipper extends CustomClipper<Path> {
  const _ExpandingPageClipper({required this.rect, required this.radius});

  final Rect rect;
  final double radius;

  @override
  Path getClip(Size size) {
    return Path()
      ..addRRect(
        RRect.fromRectAndRadius(rect, Radius.circular(radius)),
      );
  }

  @override
  bool shouldReclip(_ExpandingPageClipper oldClipper) {
    return oldClipper.rect != rect || oldClipper.radius != radius;
  }
}

/// iOS-style spring with a gentle rise and a tiny settle overshoot.
///
/// Uses the SwiftUI spring model (response + damping ratio) sampled over the
/// route duration. The softer response avoids the abrupt "fast then stop"
/// feel of the shorter SpringBoard timing.
class _IosSpringCurve extends Curve {
  const _IosSpringCurve({
    this.response = 0.42,
    this.dampingRatio = 0.86,
    this.duration = 0.48,
  });

  final double response;
  final double dampingRatio;
  final double duration;

  double _position(double seconds) {
    final omega0 = 2 * math.pi / response;
    final zeta = dampingRatio;
    if (zeta >= 1) {
      final envelope = math.exp(-omega0 * seconds);
      return 1 - envelope * (1 + omega0 * seconds);
    }
    final omegaD = omega0 * math.sqrt(1 - zeta * zeta);
    final envelope = math.exp(-zeta * omega0 * seconds);
    return 1 -
        envelope *
            (math.cos(omegaD * seconds) +
                (zeta * omega0 / omegaD) * math.sin(omegaD * seconds));
  }

  @override
  double transformInternal(double t) {
    if (t <= 0) return 0;
    if (t >= 1) return 1;
    final end = _position(duration);
    return (_position(t * duration) / end).clamp(0.0, 1.0);
  }
}
