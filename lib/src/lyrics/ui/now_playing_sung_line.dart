import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/track_id.dart';
import '../../text/domain/line_reading.dart';
import '../domain/lyrics.dart';
import '../domain/reading/reading_sweep.dart';
import '../domain/translation/translation_size.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/reading/lyrics_reading_provider.dart';
import '../state/translation/translation_layout_provider.dart';
import '../state/translation/translation_providers.dart';
import 'lyric_sweep.dart';
import 'lyrics_gap_mark.dart';
import 'reading/reading_text_styles.dart' show readingLangLocale;
import 'style/code_font.dart' show lyricsFace;
import 'sung_clock.dart';
import 'translation/line_translation.dart';
import 'translation/shown_translation.dart';
import 'translation/translation_placeholder.dart';

/// One row of the lyric line under the cover: its text size and line height
/// at 100 % text. The lyrics text size and alignment settings do not apply.
class SungLineRow {
  const SungLineRow._(this.fontSize, this.lineHeight, this.letterSpacing);

  SungLineRow.translation(TranslationSize size) : this._(size.card, 20, 0.25);

  /// The translation in the block under the title, on a lower row: 13 at
  /// most, so tall marks are not clipped.
  SungLineRow.titleTranslation(TranslationSize size)
    : this._(math.min(size.card, 13), 16, 0.25);

  /// [SungLineRow.original] on the row height of the block under the title.
  factory SungLineRow.titleOriginal(TranslationSize size) {
    final row = SungLineRow.original(size);
    return SungLineRow._(row.fontSize, small.lineHeight, row.letterSpacing);
  }

  /// The small original (and its reading row) above a replacing translation:
  /// [small] at the medium size, scaled like
  /// [TranslationSize.replacedOriginal] in whole points (10 / 12 / 14).
  factory SungLineRow.original(TranslationSize size) {
    final font =
        (small.fontSize *
                size.replacedOriginal /
                TranslationSize.medium.replacedOriginal)
            .roundToDouble();
    return SungLineRow._(
      font,
      font * small.lineHeight / small.fontSize,
      small.letterSpacing,
    );
  }

  /// The sung line, or the translation that replaces it.
  static const line = SungLineRow._(18, 24, 0);

  /// The sentence that says the state on the deck's tall lyrics page.
  static const deckState = SungLineRow._(20, 28, 0);

  /// The romanized reading row under a sung line that is not replaced.
  static const small = SungLineRow._(12, 16, 0.4);

  /// The reading, translation and next line under a sung line of two rows on
  /// the deck's tall lyrics page.
  static const deckReading = SungLineRow._(12, 18, 0.4);
  static const deckTranslation = SungLineRow._(14, 20, 0.25);
  static const deckNext = SungLineRow._(16, 24, 0);

  /// Most rows a text of the block takes before "…".
  static const maxRows = 2;

  final double fontSize;
  final double lineHeight;
  final double letterSpacing;

  double heightIn(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(fontSize) * lineHeight / fontSize;

  /// The style of [text].
  TextStyle styleOf(BuildContext context, Color color, [String text = '']) =>
      lyricsFace(
        Theme.of(context).textTheme.bodyLarge!.copyWith(
          fontSize: fontSize,
          height: lineHeight / fontSize,
          fontWeight: switch (this) {
            line || deckState => FontWeight.w700,
            deckNext => FontWeight.w600,
            _ => FontWeight.w400,
          },
          letterSpacing: letterSpacing,
          color: color,
        ),
        text,
      );

  /// How many rows [text] takes in [width], [maxLines] at most.
  int linesIn(
    BuildContext context,
    String text, {
    required double width,
    required int maxLines,
    Locale? locale,
  }) {
    var style = styleOf(context, const Color(0xFF000000), text);
    if (locale != null) style = style.copyWith(locale: locale);
    final painter = TextPainter(
      text: TextSpan(text: text, style: style),
      maxLines: maxLines,
      locale: locale,
      strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true),
      textDirection: lyricDirectionOf(text) ?? Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: width);
    final lines = painter.computeLineMetrics().length;
    painter.dispose();
    return lines;
  }

  /// [text] start aligned for the deck: "…" after [maxLines], or with one
  /// line a fade at the edge unless [overflow] says otherwise.
  Widget deckText(
    BuildContext context,
    String text, {
    required Color color,
    int maxLines = 1,
    TextDirection? direction,
    Locale? locale,
    TextOverflow? overflow,
  }) {
    var style = styleOf(context, color, text);
    if (locale != null) style = style.copyWith(locale: locale);
    return Text(
      text,
      maxLines: maxLines,
      softWrap: maxLines > 1,
      overflow:
          overflow ??
          (maxLines > 1 ? TextOverflow.ellipsis : TextOverflow.fade),
      textDirection: direction ?? lyricDirectionOf(text),
      locale: locale,
      style: style,
      strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true),
    );
  }

  /// [text] centred, "…" when it is longer than [maxLines]; with [underTitle]
  /// one start aligned line that fades at the edge. The strut keeps the row
  /// height for a script the app font does not have.
  Widget text(
    BuildContext context,
    String text, {
    required Color color,
    int maxLines = maxRows,
    TextDirection? direction,
    Locale? locale,
    bool underTitle = false,
  }) {
    final baseStyle = styleOf(context, color, text);
    final style = locale == null
        ? baseStyle
        : baseStyle.copyWith(locale: locale);
    return Text(
      text,
      maxLines: underTitle ? 1 : maxLines,
      softWrap: !underTitle,
      overflow: underTitle ? TextOverflow.fade : TextOverflow.ellipsis,
      textAlign: underTitle ? TextAlign.start : TextAlign.center,
      textDirection: direction ?? lyricDirectionOf(text),
      locale: locale,
      style: style,
      strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true),
    );
  }
}

/// The line of synced [lyrics] being sung, with its romanized reading and
/// translation. It watches the line index itself, so a new line rebuilds
/// nothing above it. Empty before the first line.
class SungLine extends ConsumerWidget {
  const SungLine({
    super.key,
    required this.trackId,
    required this.lyrics,
    required this.translationSize,
    this.underTitle = false,
  });

  final TrackId trackId;
  final Lyrics lyrics;
  final TranslationSize translationSize;
  final bool underTitle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(playingLyricsLineProvider);
    final layout = ref.watch(translationLayoutProvider(trackId));
    final reading = ref
        .watch(lyricsReadingProvider((trackId: trackId, lyrics: lyrics)))
        .asData
        ?.value;
    final lyricsLocale = readingLangLocale(
      ref.watch(lyricsDetectedLangProvider((trackId: trackId, lyrics: lyrics))),
    );
    final lines = lyrics.lines;
    final line = index < 0 || index >= lines.length ? null : lines[index];
    final lineReading = line == null ? null : reading?.readingFor(line);
    return TranslationPresence(
      trackId: trackId,
      active: layout != null,
      child: SungClock(
        lyrics: lyrics,
        line: line,
        builder: (context, position) => line == null
            ? const SizedBox.shrink()
            : _FadeIn(
                key: ValueKey((trackId, index)),
                child: KGroundAccent(
                  builder: (context, accent) => line.isGap
                      ? Align(
                          alignment: underTitle
                              ? AlignmentDirectional.centerStart
                              : Alignment.center,
                          child: LyricsGapMark(active: true, color: accent),
                        )
                      : _SungRows(
                          trackId: trackId,
                          line: line,
                          reading: lineReading,
                          position: position,
                          layout: layout,
                          accent: accent,
                          translationSize: translationSize,
                          underTitle: underTitle,
                          locale: lyricsLocale,
                        ),
                ),
              ),
      ),
    );
  }
}

/// One sung line: the line alone, with its reading row and/or translation, or
/// the small original (plus reading row) above a replacing translation.
/// Furigana is omitted here because the compact 24 dp row has no room above it.
class _SungRows extends ConsumerWidget {
  const _SungRows({
    required this.trackId,
    required this.line,
    required this.reading,
    required this.position,
    required this.layout,
    required this.accent,
    required this.translationSize,
    required this.underTitle,
    required this.locale,
  });

  final TrackId trackId;
  final LyricLine line;
  final LineReading? reading;

  /// Sweeps the line and its reading; the translation is never swept.
  final ValueListenable<Duration>? position;

  /// Null while translation is off: then none is asked for.
  final TranslationLayout? layout;
  final Color accent;
  final TranslationSize translationSize;
  final bool underTitle;
  final Locale? locale;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = this.layout;
    final shown = layout == null
        ? (text: null, pending: false)
        : ref.watch(
            trackTranslationProvider(trackId)
                .select((v) => lineTranslationOf(line, v)),
          );
    final quiet = Theme.of(context).colorScheme.onSurfaceVariant;
    // Under the title the bar carries the colour.
    final strong = underTitle
        ? Theme.of(context).colorScheme.onSurface
        : accent;
    final shownOriginal = reading?.shownText(line.text) ?? line.text;
    final readingText = reading != null && reading!.hasText
        ? reading!.text
        : null;
    final translated = shown.text;
    final rtl = layout != null && layout.rtl ? TextDirection.rtl : null;
    const main = SungLineRow.line;
    final extra = underTitle
        ? SungLineRow.titleTranslation(translationSize)
        : SungLineRow.translation(translationSize);
    final original = underTitle
        ? SungLineRow.titleOriginal(translationSize)
        : SungLineRow.original(translationSize);
    final hasTranslationRow = translated != null || shown.pending;
    final mainCap = readingText != null && hasTranslationRow
        ? 1
        : SungLineRow.maxRows;
    final words = position == null
        ? const <LyricWord>[]
        : lyricShownWords(line.words, line.text, shownOriginal);
    final readingWords = readingText == null
        ? const <LyricWord>[]
        : readingSweep(words, reading!.segments);
    final full = Theme.of(context).colorScheme.onSurface;
    // A swept small row is in the full colour once sung.
    final originalColor = words.isEmpty ? quiet : full;
    final readingColor = readingWords.isEmpty ? quiet : full;
    Widget swept(Widget row, List<LyricWord> words, [double? unsung]) =>
        sweptText(
          row,
          spans: lyricSweepSpans(words),
          position: position,
          unsung: unsung ?? lyricUnsung,
        );
    // The accent keeps more of its colour than the text does.
    final mainUnsung = underTitle ? lyricUnsung : lyricUnsungOnCover;
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: translated != null && layout!.replace
          ? [
              swept(
                original.text(
                  context,
                  shownOriginal,
                  color: originalColor,
                  maxLines: readingText != null ? 1 : SungLineRow.maxRows,
                  locale: locale,
                  underTitle: underTitle,
                ),
                words,
              ),
              if (readingText != null)
                swept(
                  original.text(
                    context,
                    readingText,
                    color: readingColor,
                    maxLines: 1,
                    underTitle: underTitle,
                  ),
                  readingWords,
                ),
              main.text(
                context,
                translated,
                color: strong,
                direction: rtl,
                maxLines: mainCap,
                underTitle: underTitle,
              ),
            ]
          : [
              swept(
                main.text(
                  context,
                  shownOriginal,
                  color: strong,
                  maxLines: mainCap,
                  locale: locale,
                  underTitle: underTitle,
                ),
                words,
                mainUnsung,
              ),
              if (readingText != null)
                swept(
                  SungLineRow.small.text(
                    context,
                    readingText,
                    color: readingColor,
                    maxLines: 1,
                    underTitle: underTitle,
                  ),
                  readingWords,
                ),
              if (translated != null)
                extra.text(
                  context,
                  translated,
                  color: quiet,
                  direction: rtl,
                  maxLines: readingText != null ? 1 : SungLineRow.maxRows,
                  underTitle: underTitle,
                )
              else if (shown.pending)
                SizedBox(
                  height: extra.heightIn(context),
                  child: Align(
                    alignment: underTitle
                        ? AlignmentDirectional.centerStart
                        : Alignment.center,
                    child: TranslationPlaceholder(
                      style: extra.styleOf(context, quiet),
                      centered: !underTitle,
                    ),
                  ),
                ),
            ],
    );
  }
}

/// Fades [child] in once, when it is first built; at once with animations off.
class _FadeIn extends StatelessWidget {
  const _FadeIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: KMotion.lineFade,
      builder: (context, opacity, child) =>
          Opacity(opacity: opacity, child: child),
      child: child,
    );
  }
}
