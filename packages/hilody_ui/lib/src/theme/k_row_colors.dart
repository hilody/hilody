import 'package:material_color_utilities/material_color_utilities.dart'
    show Hct;
import 'package:material_ui/material_ui.dart';

/// Colours of a list row (`KMediaCard`): the neutral fill every row draws and
/// the gradient of the row that is playing. Theme-only: neither follows a
/// cover.
abstract final class KRowColors {
  /// Ink of a disabled two-line row; [selected] when it sits on the
  /// [KRowColors.selected] fill. These are opaque tones so the title and
  /// subtitle keep their hierarchy after the row is disabled instead of
  /// compositing one opacity over both lines.
  static Color disabledTitle(
    ColorScheme scheme,
    Brightness brightness, {
    bool danger = false,
    bool selected = false,
  }) {
    final source = danger ? scheme.error : scheme.onSurface;
    final hct = Hct.fromInt(source.toARGB32());
    final tone = selected
        ? (brightness == Brightness.dark ? 90.0 : 30.0)
        : (brightness == Brightness.dark ? 74.0 : 42.0);
    final chroma = danger ? hct.chroma / 2 : hct.chroma;
    return Color(Hct.from(hct.hue, chroma, tone).toInt());
  }

  static Color disabledSubtitle(
    ColorScheme scheme,
    Brightness brightness, {
    bool danger = false,
    bool selected = false,
  }) {
    final source = danger ? scheme.error : scheme.onSurfaceVariant;
    final hct = Hct.fromInt(source.toARGB32());
    final tone = selected
        ? (brightness == Brightness.dark ? 78.0 : 45.0)
        : (brightness == Brightness.dark ? 61.0 : 53.0);
    final chroma = danger ? hct.chroma / 2 : hct.chroma;
    return Color(Hct.from(hct.hue, chroma, tone).toInt());
  }

  static Color disabledIcon(ColorScheme scheme, Brightness brightness) =>
      disabledSubtitle(scheme, brightness);

  /// Fill of a plain row: white 5 % on a dark theme, black 4.5 % on a light
  /// one. Translucent, so it keeps the tone of whatever is under the row
  /// (page, sheet, tinted album page).
  static Color fill(Brightness brightness) => brightness == Brightness.dark
      ? Colors.white.withValues(alpha: 0.05)
      : Colors.black.withValues(alpha: 0.045);

  /// Left-to-right (start to end) gradient of the playing row:
  /// `primaryContainer`, solid to 25 %, then `tertiaryContainer`.
  static LinearGradient playingGradient(ColorScheme scheme) => LinearGradient(
    begin: AlignmentDirectional.centerStart,
    end: AlignmentDirectional.centerEnd,
    colors: [
      scheme.primaryContainer,
      scheme.primaryContainer,
      scheme.tertiaryContainer,
    ],
    stops: const [0, 0.25, 1],
  );

  /// Text and icon colour on the playing row ([playingGradient]).
  static Color playingInk(ColorScheme scheme) => scheme.onPrimaryContainer;

  /// Tone of the dark-theme selected fill: with white text the tone distance
  /// (60) keeps the contrast at 4.5:1 or more by construction.
  static const double _darkSelectedTone = 40;

  /// Fill of a row in the multi-select set. Light: `secondaryFixedDim`. Dark:
  /// the hue and chroma of `secondary` at tone 40, so it follows a cover-seeded
  /// scheme. Pickers keep `secondaryContainer`.
  static Color selected(ColorScheme scheme, Brightness brightness) {
    if (brightness != Brightness.dark) return scheme.secondaryFixedDim;
    final hct = Hct.fromInt(scheme.secondary.toARGB32());
    return Color(Hct.from(hct.hue, hct.chroma, _darkSelectedTone).toInt());
  }

  /// Text and icon colour on [selected]: `onSecondaryFixed` on light, white on
  /// dark.
  static Color onSelected(ColorScheme scheme, Brightness brightness) =>
      brightness == Brightness.dark ? Colors.white : scheme.onSecondaryFixed;

  /// Alpha of the secondary text and icons on a playing or selected row.
  static const double containerSoftAlpha = 0.85;

  /// Alpha of the `onSurface` state layer over a row.
  static const double hoverAlpha = 0.08;
  static const double pressAlpha = 0.10;
}
