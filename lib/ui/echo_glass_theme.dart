import 'package:flutter/material.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Resolves the global glass tint for the current brightness.
///
/// 0 is clear, 1 is strongly tinted. The factor keeps the default around the
/// package's iOS 27 appearance while allowing a wider transparent range.
Color echoGlassTintColor(Brightness brightness, double tint) {
  final t = tint.clamp(0.0, 1.0);
  final base = brightness == Brightness.dark
      ? GlassThemeSettings.ios27Dark.glassColor!
      : GlassThemeSettings.ios27Light.glassColor!;
  const defaultTint = 0.45;
  final maxAlpha = brightness == Brightness.dark ? 0.38 : 0.88;
  // The default position reproduces the package's calibrated look; the left
  // end is fully clear and the right end adds more tint.
  final alpha = t <= defaultTint
      ? base.a * (t / defaultTint)
      : base.a + (maxAlpha - base.a) * ((t - defaultTint) / (1 - defaultTint));
  return base.withValues(alpha: alpha.clamp(0.0, 1.0));
}

/// Builds the app-wide Liquid Glass theme for a transparency/tint level.
GlassThemeData buildEchoGlassTheme(double tint) {
  final t = tint.clamp(0.0, 1.0);
  // Preserve the package's default look at the default slider position, but
  // fade blur/frost to zero at the clear end and add a little more toward
  // the tinted end.
  const defaultTint = 0.45;
  final clarity = (t / defaultTint).clamp(0.0, 1.0);
  final blurFactor = t <= defaultTint
      ? (t / defaultTint)
      : 1 + 0.6 * ((t - defaultTint) / (1 - defaultTint));
  final frostOpacityFactor = clarity;
  final lightBase = GlassThemeSettings.ios27Light;
  final darkBase = GlassThemeSettings.ios27Dark;
  final light = GlassThemeVariant.light.copyWith(
    settings: lightBase.copyWith(
      glassColor: echoGlassTintColor(Brightness.light, t),
      blur: lightBase.blur! * blurFactor,
      blurWeight: lightBase.blurWeight! * blurFactor,
      frost: lightBase.frost! * blurFactor,
      frostOpacity: lightBase.frostOpacity! * frostOpacityFactor,
      thickness: lightBase.thickness!,
      saturation: 1 + (lightBase.saturation! - 1) * clarity,
    ),
  );
  final dark = GlassThemeVariant.dark.copyWith(
    settings: darkBase.copyWith(
      glassColor: echoGlassTintColor(Brightness.dark, t),
      blur: darkBase.blur! * blurFactor,
      blurWeight: darkBase.blurWeight! * blurFactor,
      frost: darkBase.frost! * blurFactor,
      frostOpacity: darkBase.frostOpacity! * frostOpacityFactor,
      thickness: darkBase.thickness!,
      saturation: 1 + (darkBase.saturation! - 1) * clarity,
      bodyShade: darkBase.bodyShade! * clarity,
    ),
  );
  return GlassThemeData(light: light, dark: dark);
}
