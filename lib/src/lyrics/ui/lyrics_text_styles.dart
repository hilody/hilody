import 'package:material_ui/material_ui.dart';

import '../domain/lyrics_display_prefs.dart';
import 'style/code_font.dart' show lyricsFace;

/// The least opacity a line that is not sung may have under this theme,
/// whatever the dimming setting: over a picture it must stay readable.
@immutable
class LyricsDimFloor extends ThemeExtension<LyricsDimFloor> {
  const LyricsDimFloor(this.alpha, {this.added, this.colour});

  final double alpha;

  /// Set on a ground of its own: the opacity of the translation and the
  /// reading under a line, whatever their own rule says.
  final double? added;

  /// Of a skin with a ground of its own: the translation and the reading under
  /// a line are of this colour, at its own opacity, and are not swept.
  final Color? colour;

  @override
  LyricsDimFloor copyWith() => this;

  @override
  LyricsDimFloor lerp(LyricsDimFloor? other, double t) => this;
}

/// Alpha of `onSurface` for a line that is not sung.
double lyricsDimAlpha(BuildContext context, LyricsDim dim) {
  final floor = Theme.of(context).extension<LyricsDimFloor>()?.alpha ?? 0;
  return dim.alpha < floor ? floor : dim.alpha;
}

/// Synced line: every line has the same size and weight; only the colour and
/// the scale (done by the line widget) tell the current one. Others are
/// `onSurface` at the user's dim level.
TextStyle lyricsLineStyle(
  BuildContext context, {
  required double size,
  required bool current,
  required LyricsDim dim,
  String text = '',
  double height = 1.3,
}) {
  final scheme = Theme.of(context).colorScheme;
  return lyricsFace(
    Theme.of(context).textTheme.bodyLarge!.copyWith(
      fontSize: size,
      fontWeight: FontWeight.w700,
      height: height,
      letterSpacing: 0,
      color: current
          ? scheme.onSurface
          : scheme.onSurface.withValues(alpha: lyricsDimAlpha(context, dim)),
    ),
    text,
  );
}

/// Plain lyrics: smaller, regular, all the same colour (no highlight).
TextStyle lyricsPlainStyle(BuildContext context, {required double size}) {
  return Theme.of(context).textTheme.bodyLarge!.copyWith(
    fontSize: size,
    fontWeight: FontWeight.w400,
    height: 1.5,
    letterSpacing: 0,
    color: Theme.of(context).colorScheme.onSurface,
  );
}

/// The note above plain lyrics.
TextStyle? lyricsNoteStyle(BuildContext context) =>
    Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant);

/// [LyricsAlign] as a text alignment.
TextAlign lyricsTextAlign(LyricsAlign align) =>
    align == LyricsAlign.center ? TextAlign.center : TextAlign.start;
