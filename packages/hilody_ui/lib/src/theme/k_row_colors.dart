import 'package:material_color_utilities/material_color_utilities.dart'
    show Hct;
import 'package:material_ui/material_ui.dart';

/// Row fills and foreground colours for the active theme.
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

  /// Only the title changes for playback. Selected rows keep their own ink,
  /// including the separate secondary-container pair used by pickers.
  static ({Color title, Color ink, Color soft}) mediaInk(
    ColorScheme scheme,
    Brightness brightness, {
    required bool current,
    required bool selected,
    required bool dimmed,
    bool picker = false,
  }) {
    final dimOnFill = selected && !picker;
    final ink = dimmed
        ? disabledTitle(scheme, brightness, selected: dimOnFill)
        : !selected
        ? scheme.onSurface
        : picker
        ? scheme.onSecondaryContainer
        : onSelected(scheme, brightness);
    final soft = dimmed
        ? disabledSubtitle(scheme, brightness, selected: dimOnFill)
        : selected
        ? ink.withValues(alpha: containerSoftAlpha)
        : scheme.onSurfaceVariant;
    return (
      title: current && !selected ? scheme.primary : ink,
      ink: ink,
      soft: soft,
    );
  }

  /// Alpha of the secondary text and icons on a selected row.
  static const double containerSoftAlpha = 0.85;

  /// Alpha of the `onSurface` state layer over a row.
  static const double hoverAlpha = 0.08;
  static const double pressAlpha = 0.10;

  /// Press of a menu or suggestion row, one step stronger than a list row.
  static const double menuPressAlpha = 0.12;

  static Color hover(Color ink) => ink.withValues(alpha: hoverAlpha);
  static Color press(Color ink) => ink.withValues(alpha: pressAlpha);
  static Color menuPress(Color ink) => ink.withValues(alpha: menuPressAlpha);
}
