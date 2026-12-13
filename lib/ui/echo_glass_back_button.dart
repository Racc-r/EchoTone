import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import 'echo_glass_motion.dart';
import 'echo_glass_ui_scope.dart';
import 'echo_ui.dart';

/// Shared back button for secondary pages.
class EchoGlassBackButton extends StatelessWidget {
  const EchoGlassBackButton({super.key, required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    if (!EchoGlassUiScope.of(context)) {
      return IconButton(
        tooltip: '返回',
        onPressed: onPressed,
        icon: const EchoIcon(
          icon: Icons.arrow_back_outlined,
          size: EchoUiSpec.iconSizeCard,
        ),
      );
    }
    final colors = MiuixTheme.of(context).colors;
    return Tooltip(
      message: '返回',
      child: GlassIconButton(
        icon: const Icon(Icons.arrow_back_outlined),
        onPressed: onPressed,
        size: 44,
        iconSize: EchoUiSpec.iconSizeCard,
        iconColor: colors.onSurface,
        semanticLabel: '返回',
        interactionScale: 0.98,
        anchorStretchSettings: echoGlassButtonStretch,
      ),
    );
  }
}
