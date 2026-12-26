import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/lyrics_display_prefs.dart';
import 'code_skin.dart';
import 'lyric_rows.dart';

/// The faintest the setting fades a sung line to, and the band over the sung
/// one.
const double codeFaintest = 0.58;
const double codeBandAlpha = 0.16;

/// The colours of a row.
typedef CodeColors = ({
  Color words,
  Color name,
  Color call,
  Color code,
  Color comment,
});

/// From the theme, over the [grounds] the page paints. A line not sung is one
/// colour; else the quieter colours move towards the words' until they read 3
/// to 1 on every ground: the sung line under its band, a sung one at the
/// faintest the setting fades to.
CodeColors codeColors(
  ColorScheme scheme, {
  required Color accent,
  required List<Color> grounds,
  required LyricPhase phase,
  required LyricsDim dim,
  CodePalette? skin,
  bool marker = false,
}) {
  final words = skin?.text ?? scheme.onSurface;
  if (phase == LyricPhase.upcoming) {
    return (
      words: words,
      name: words,
      call: words,
      code: words,
      comment: words,
    );
  }
  final current = phase == LyricPhase.current;
  // Under a marker only the words stand on the line's colour.
  final fill = skin == null
      ? accent.withValues(alpha: codeBandAlpha)
      : marker
      ? null
      : skin.line;
  final behind = current && fill != null
      ? [for (final ground in grounds) Color.alphaBlend(fill, ground)]
      : grounds;
  final opacity = current || dim == LyricsDim.off
      ? 1.0
      : skin?.faintest ?? codeFaintest;
  bool reads(Color color) => behind.every(
    (ground) =>
        contrastRatio(
          Color.alphaBlend(color.withValues(alpha: opacity), ground),
          ground,
        ) >=
        3,
  );
  Color lifted(Color color) {
    for (var share = 0.0; share < 1; share += 0.1) {
      final mixed = Color.lerp(color, words, share)!;
      if (reads(mixed)) return mixed;
    }
    return words;
  }

  return (
    words: words,
    name: lifted(skin?.name ?? accent),
    call: lifted(skin?.call ?? scheme.secondary),
    code: lifted(skin?.code ?? scheme.onSurfaceVariant),
    comment: skin == null ? words : lifted(skin.comment),
  );
}
