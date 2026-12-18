import 'package:liquid_glass_widgets/liquid_glass_widgets.dart';

/// Shared press-stretch for the app's glass buttons.
///
/// Slightly springier than the package's default `nativeTremor`, while keeping
/// the press scale at 1.0 so the button does not allocate extra texture
/// headroom on midrange devices.
const AnchorStretchSettings echoGlassButtonStretch = AnchorStretchSettings(
  intensity: 0.12,
  squashFactor: 0.11,
  translationDamping: 0.1,
  bounciness: 0.01,
);
