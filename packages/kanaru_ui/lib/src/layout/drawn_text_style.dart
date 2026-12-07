import 'package:material_ui/material_ui.dart';

/// The style a [Text] under [context] really draws [style] in: the system
/// bold-text setting and the text-spacing overrides of the [MediaQuery]
/// (line height, letter and word spacing) applied as `Text` applies them.
///
/// A widget that measures text with a `TextPainter` to decide a layout must
/// measure with this style, or it measures narrower (or shorter) than the
/// `Text` it then draws. It reads the [MediaQuery] aspects, so a change of
/// the setting rebuilds the caller, and the returned style compares by value,
/// so a cache keyed on it measures again.
TextStyle drawnTextStyle(BuildContext context, TextStyle style) {
  var drawn = style;
  if (MediaQuery.boldTextOf(context)) {
    drawn = drawn.merge(const TextStyle(fontWeight: FontWeight.bold));
  }
  final height = MediaQuery.maybeLineHeightScaleFactorOverrideOf(context);
  final letters = MediaQuery.maybeLetterSpacingOverrideOf(context);
  final words = MediaQuery.maybeWordSpacingOverrideOf(context);
  if (height == null && letters == null && words == null) return drawn;
  return drawn.merge(
    TextStyle(height: height, letterSpacing: letters, wordSpacing: words),
  );
}
