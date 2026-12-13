import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_miuix/miuix.dart';
import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

import '../core/adaptive_layout.dart';
import '../core/display_settings.dart';
import 'echo_glass_back_button.dart';
import 'echo_glass_theme.dart';
import 'echo_layout.dart';
import 'echo_ui.dart';

/// Apple-style Liquid Glass display controls.
class DisplaySettingsPage extends StatefulWidget {
  const DisplaySettingsPage({super.key});

  @override
  State<DisplaySettingsPage> createState() => _DisplaySettingsPageState();
}

class _DisplaySettingsPageState extends State<DisplaySettingsPage> {
  late double _previewTint = DisplaySettings.glassTint.value;

  void _updatePreview(double value) {
    setState(() => _previewTint = value);
  }

  void _commit(double value) {
    unawaited(DisplaySettings.setGlassTint(value));
  }

  @override
  Widget build(BuildContext context) {
    final colors = MiuixTheme.of(context).colors;
    final constraints = BoxConstraints.tight(MediaQuery.sizeOf(context));
    return EchoPageScaffold(
      title: '显示设置',
      leading: EchoGlassBackButton(
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      content: (_, padding) => EchoResponsiveBody(
        scaffoldPadding: padding,
        topPadding: EchoUiSpec.spaceMd,
        constraints: constraints,
        child: SingleChildScrollView(
          padding: AdaptiveLayout.floatingNavScrollPadding(
            context,
            constraints,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildPreview(),
              const SizedBox(height: EchoUiSpec.spaceLg),
              Container(
                padding: const EdgeInsets.all(EchoUiSpec.spaceLg),
                decoration: BoxDecoration(
                  color: Theme.of(context).brightness == Brightness.dark
                      ? colors.surfaceContainerHigh
                      : colors.surface,
                  borderRadius:
                      BorderRadius.circular(EchoUiSpec.cardCornerRadius),
                  border: Border.all(
                    color: colors.outline.withValues(alpha: 0.12),
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Theme.of(context).brightness == Brightness.dark
                          ? Colors.black.withValues(alpha: 0.35)
                          : colors.onSurface.withValues(alpha: 0.06),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.opacity_outlined,
                          size: EchoUiSpec.iconSizeButton,
                          color: colors.onSurfaceVariantSummary,
                        ),
                        Expanded(
                          child: GlassSlider(
                            value: _previewTint,
                            onChanged: _updatePreview,
                            onChangeEnd: _commit,
                            label: '液态玻璃透明度',
                            activeColor: colors.primary.withValues(alpha: 0.55),
                            inactiveColor:
                                colors.outline.withValues(alpha: 0.18),
                            thumbColor: Colors.white,
                            quality: GlassQuality.premium,
                            useOwnLayer: true,
                            settings: const LiquidGlassSettings(
                              glassColor: Color(0x33FFFFFF),
                              thickness: 18,
                              blur: 3,
                              lightIntensity: 0.8,
                              glowIntensity: 0.9,
                              chromaticAberration: 0.02,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.blur_on_outlined,
                          size: EchoUiSpec.iconSizeButton,
                          color: colors.onSurfaceVariantSummary,
                        ),
                      ],
                    ),
                    const SizedBox(height: EchoUiSpec.spaceSm),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        EchoText(
                          '完全透明',
                          fontSize: EchoUiSpec.fontSizeFootnote,
                          color: colors.onSurfaceVariantSummary,
                        ),
                        EchoText(
                          '更着色',
                          fontSize: EchoUiSpec.fontSizeFootnote,
                          color: colors.onSurfaceVariantSummary,
                        ),
                      ],
                    ),
                    const SizedBox(height: EchoUiSpec.spaceMd),
                    EchoText(
                      '向左完全透明，向右提高不透明度与对比度；设置会应用到卡片、底栏和控件。',
                      fontSize: EchoUiSpec.fontSizeFootnote,
                      color: colors.onSurfaceVariantSummary,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildPreview() {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return GlassTheme(
      data: buildEchoGlassTheme(_previewTint),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(28),
        child: SizedBox(
          height: 250,
          child: Stack(
            fit: StackFit.expand,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  return Stack(
                    children: [
                      Container(
                        width: constraints.maxWidth,
                        height: 250,
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [
                              Theme.of(context).colorScheme.primary,
                              Theme.of(context).colorScheme.secondary,
                              Theme.of(context).colorScheme.tertiary,
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        left: EchoUiSpec.spaceXl,
                        top: EchoUiSpec.spaceXl,
                        child: EchoText(
                          '欢迎来到同频',
                          fontSize: 24,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                          style: const TextStyle(
                            shadows: [
                              Shadow(color: Colors.black26, blurRadius: 12),
                            ],
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
              if (dark)
                Positioned.fill(
                  child: IgnorePointer(
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: 0.38),
                    ),
                  ),
                ),
              Positioned(
                left: EchoUiSpec.spaceLg,
                right: EchoUiSpec.spaceLg,
                bottom: EchoUiSpec.spaceLg,
                child: GlassContainer(
                  padding: const EdgeInsets.symmetric(
                    horizontal: EchoUiSpec.spaceLg,
                    vertical: EchoUiSpec.spaceMd,
                  ),
                  shape: const LiquidRoundedRectangle(borderRadius: 22),
                  quality: GlassQuality.premium,
                  settings: LiquidGlassSettings(
                    glassColor: Colors.white.withValues(
                      alpha: 0.22 * _previewTint,
                    ),
                    thickness: 56,
                    blur: 5 * _previewTint,
                    frost: 6 * _previewTint,
                    frostOpacity: 0.35 * _previewTint,
                    lightIntensity: 0.85,
                    refractiveIndex: 1.4,
                    chromaticAberration: 0.03,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.search,
                        size: EchoUiSpec.iconSizeButton,
                        color: dark ? Colors.white : const Color(0xFF1C1C1E),
                      ),
                      const SizedBox(width: EchoUiSpec.spaceSm),
                      EchoText(
                        '搜索',
                        color: dark
                            ? Colors.white.withValues(alpha: 0.78)
                            : const Color(0xFF5A5A5E),
                        fontSize: EchoUiSpec.fontSizeBody,
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
