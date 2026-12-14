import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'echo_glass_motion.dart';
import 'echo_glass_ui_scope.dart';
import 'echo_ui.dart';

/// Liquid Glass action button.
///
/// Draws the iOS-style glass material. Primary actions use
/// [GlassButtonStyle.filled] with the theme primary tint so the hierarchy
/// still reads without introducing a second solid-blue button style.
class EchoLiquidButton extends StatelessWidget {
  const EchoLiquidButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.enabled = true,
    this.expand = false,
    this.accent = false,
    this.style = GlassButtonStyle.filled,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool enabled;
  final bool expand;
  final bool accent;
  final GlassButtonStyle style;

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final effectiveEnabled = enabled && onPressed != null;
    if (!EchoGlassUiScope.of(context)) {
      final fallback = EchoButton(
        onPressed: effectiveEnabled ? onPressed : null,
        colors:
            accent ? MiuixButtonDefaults.buttonColorsPrimary(context) : null,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontFamily: 'MiSans',
            fontSize: EchoUiSpec.fontSizeBody,
            fontWeight: FontWeight.w500,
            color: MiuixTheme.of(context).colors.onSurface,
            decoration: TextDecoration.none,
          ),
        ),
      );
      if (!expand) return Center(child: fallback);
      return SizedBox(
        width: double.infinity,
        child: fallback,
      );
    }
    final button = GlassButton.custom(
      onTap: effectiveEnabled ? onPressed! : () {},
      enabled: effectiveEnabled,
      width: expand ? double.infinity : null,
      height: 48,
      style: style,
      interactionScale: 0.98,
      anchorStretchSettings: echoGlassButtonStretch,
      tintColor: accent ? colors.primary : null,
      shape: const LiquidRoundedRectangle(borderRadius: 24),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: EchoUiSpec.iconSizeButton,
              color: colors.onSurface,
            ),
            const SizedBox(width: EchoUiSpec.spaceSm),
            Text(
              label,
              style: TextStyle(
                fontFamily: 'MiSans',
                fontSize: EchoUiSpec.fontSizeBody,
                fontWeight: FontWeight.w500,
                color: colors.onSurface,
                decoration: TextDecoration.none,
              ),
            ),
          ],
        ),
      ),
    );
    if (!expand) return Center(child: button);
    return SizedBox(width: double.infinity, height: 48, child: button);
  }
}
