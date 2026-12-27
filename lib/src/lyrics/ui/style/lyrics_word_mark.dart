import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../plugins/domain/package/lyrics_spec.dart';
import '../../../plugins/domain/package/seekbar_spec.dart' show SkinColor;
import '../../../plugins/domain/package/skin_contrast.dart';
import 'lyrics_skin_paint.dart';

/// The mark of the word being sung as the `activeWord` of a skin asks, held to
/// what reads; its words come from the line it is drawn on. Null draws the
/// word as the sung ones.
///
/// [text] is the colour of the line's words and [grounds] what they stand on.
KSweepMark? lyricsWordMark(
  LyricsActiveWord? asked,
  ColorScheme scheme, {
  required Color text,
  required Color accent,
  required List<Color> grounds,
  required double unsung,
}) {
  if (asked == null) return null;
  int rgb(Color colour) => colour.toARGB32() & 0xFFFFFF;
  Color? colour(int? value) =>
      value == null ? null : Color(0xFF000000 | value);
  int? resolved(SkinColor? of) {
    final found = lyricsSkinColour(of, scheme);
    return found == null ? null : rgb(found);
  }

  final underline = asked.mark == LyricsWordMark.underline;
  final found = activeWordColours(
    pill: asked.mark == LyricsWordMark.pill,
    underline: underline,
    color: resolved(asked.color),
    markColor: resolved(asked.markColor),
    accent: rgb(accent),
    words: rgb(text),
    grounds: [for (final ground in grounds) rgb(ground)],
    unsung: unsung,
  );
  if (found.ink == null && found.fill == null) return null;
  return KSweepMark(
    words: const [],
    ink: colour(found.ink),
    fill: colour(found.fill),
    underline: underline,
    unsung: found.unsung,
  );
}
