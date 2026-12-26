import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/lyrics.dart';
import '../lyric_sweep.dart';
import '../lyrics_gap_mark.dart';
import '../now_playing_sung_line.dart';
import '../translation/translation_placeholder.dart';
import 'lyrics_style_look.dart';

/// What the reading and the translation take of the card.
double deckOthersHeight(BuildContext context, LyricsDeckCard card) =>
    (card.readingText == null
        ? 0.0
        : SungLineRow.deckReading.heightIn(context)) +
    (card.translated == null && !card.pending
        ? 0.0
        : SungLineRow.deckTranslation.heightIn(context));

/// The sung line on the tall card ([gap], else the gap mark, without one),
/// with its reading and translation; the line itself takes [mainLines] rows at
/// most.
List<Widget> deckSungRows(
  BuildContext context,
  LyricsDeckCard card, {
  required int mainLines,
  List<Color> veils = const [],
  Widget Function(Color accent)? gap,
}) {
  final LyricsDeckCard(
    :original,
    :readingText,
    :translated,
    :pending,
    :replace,
    :bare,
    :rtl,
    :locale,
    :position,
    :words,
    :readingWords,
  ) = card;
  const main = SungLineRow.line;
  const small = SungLineRow.deckReading;
  const extra = SungLineRow.deckTranslation;
  final scheme = Theme.of(context).colorScheme;
  final quiet = scheme.onSurfaceVariant;
  Widget swept(
    Widget row,
    List<LyricWord> words, [
    double unsung = lyricUnsung,
  ]) => sweptText(
    row,
    spans: lyricSweepSpans(words),
    position: position,
    unsung: unsung,
  );
  // Around the sweep, which needs the text right under it.
  Widget mainText(
    String text,
    List<LyricWord> words, {
    TextDirection? direction,
    Locale? locale,
  }) => KGroundAccent(
    key: ValueKey(veils.length),
    veils: veils,
    builder: (context, accent) => swept(
      main.deckText(
        context,
        text,
        color: accent,
        maxLines: mainLines,
        direction: direction,
        locale: locale,
      ),
      words,
      lyricUnsungOnCover,
    ),
  );

  return [
    if (original == null)
      SizedBox(
        height: main.heightIn(context),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: KGroundAccent(
            key: ValueKey(veils.length),
            veils: veils,
            builder: (context, accent) =>
                gap?.call(accent) ??
                LyricsGapMark(
                  active: card.visible && card.line != null,
                  color: accent,
                ),
          ),
        ),
      )
    else if (!replace)
      mainText(original, words, locale: locale)
    else if (!bare)
      swept(
        small.deckText(
          context,
          original,
          color: words.isEmpty ? quiet : scheme.onSurface,
          locale: locale,
        ),
        words,
      ),
    if (readingText != null)
      swept(
        small.deckText(
          context,
          readingText,
          color: readingWords.isEmpty ? quiet : scheme.onSurface,
        ),
        readingWords,
      ),
    if (translated != null)
      replace
          ? mainText(translated, const [], direction: rtl)
          : extra.deckText(
              context,
              translated,
              color: scheme.onSurface,
              direction: rtl,
            )
    else if (pending)
      SizedBox(
        height: extra.heightIn(context),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: TranslationPlaceholder(
            style: extra.styleOf(context, quiet),
            centered: false,
          ),
        ),
      ),
  ];
}
