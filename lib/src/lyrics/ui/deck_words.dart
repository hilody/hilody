import 'dart:math' as math;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugins/domain/package/lyrics_list_read.dart'
    show codeTextContrast;
import '../../text/domain/line_reading.dart';
import '../domain/lyric_stanzas.dart';
import '../domain/lyrics.dart';
import '../domain/reading/deck_reading.dart';
import '../domain/reading/lyrics_reading.dart';
import '../domain/reading/reading_prefs.dart';
import '../domain/translation/translation_size.dart';
import '../state/reading/reading_settings.dart';
import '../state/translation/translation_layout_provider.dart';
import '../state/translation/translation_settings.dart';
import '../state/translation/translation_view.dart';
import 'deck_roll_clock.dart';
import 'lyric_clock.dart' show LyricRange;
import 'lyric_sweep.dart';
import 'lyrics_gap_mark.dart';
import 'lyrics_text_styles.dart' show LyricsDimFloor;
import 'style/code_font.dart' show lyricsFace;
import 'style/chat_row.dart' show ChatGapContent;
import 'style/lyric_rows.dart' show LyricPhase;
import 'style/lyrics_style_look.dart';
import 'style/when_passed.dart';
import 'translation/line_translation.dart';
import 'translation/translated_line_text.dart';

/// Room between the sung line and the next ones, how many of those there are,
/// and their type.
const double _gap = KSpace.x2;
const int _nextLines = 3;
const double _nextSize = 19;
const double _nextRow = 28;

/// A row of sung words a ball bounces over is this tall against their size,
/// and the first one has this much room over it, that of a ground counted.
const double _ballRow = 36 / 23;
const double _ballRoom = KSpace.x2;

/// The deck's lyrics page as words: the line being sung large, rolling what of
/// it does not fit, its translation and reading beside it, and the next lines
/// dimmed under it.
class DeckWords extends ConsumerStatefulWidget {
  const DeckWords({
    super.key,
    required this.lyrics,
    required this.index,
    required this.room,
    required this.foot,
    required this.moves,
    required this.visible,
    required this.low,
    required this.big,
    required this.reading,
    required this.locale,
    required this.layout,
    required this.view,
    this.look = plainLyricsLook,
  });

  /// The lyrics style, which colours the words and may leave lines out.
  final LyricsStyleLook look;

  final Lyrics lyrics;

  /// The current line.
  final int index;

  /// Height for the words, and what there is under it before the edge of the
  /// screen.
  final double room;
  final double foot;

  /// See `KGroundFade.moves`.
  final Listenable? moves;
  final bool visible;

  /// The row of the deck is low: a translation takes the ruby's room.
  final bool low;

  /// Large text: the sung line alone, smaller against the text size.
  final bool big;

  final LyricsReading? reading;
  final Locale? locale;
  final TranslationLayout? layout;
  final TranslationView? view;

  @override
  ConsumerState<DeckWords> createState() => _DeckWordsState();
}

class _DeckWordsState extends ConsumerState<DeckWords> {
  @override
  Widget build(BuildContext context) {
    final lyrics = widget.lyrics;
    final lines = lyrics.lines;
    final ends = lyricLineEnds(lines);
    final at = lyricShownLine(lines, ends, widget.index);
    final sung = at < 0 || at >= lines.length || lines[at].isGap
        ? null
        : lines[at];

    final layout = widget.layout;
    final view = widget.view;
    final of = sung == null || layout == null || view == null
        ? (text: null, pending: false)
        : lineTranslationOf(sung, view);
    final translation = LineTranslation(
      text: of.text,
      // No bar pulses on a page nobody sees.
      pending: widget.visible && of.pending,
      replace: layout?.replace ?? false,
      rtl: layout?.rtl ?? false,
    );
    final reading = sung == null
        ? null
        : deckReading(
            widget.reading?.readingFor(sung),
            translating: of.text != null || of.pending,
            low: widget.low,
            big: widget.big,
          );
    final shown = sung == null
        ? null
        : reading?.shownText(sung.text) ?? sung.text;
    final words = sung == null
        ? const <LyricWord>[]
        : lyricShownWords(sung.words, sung.text, shown!);

    return DeckRollClock(
      lyrics: lyrics,
      index: sung == null ? -1 : at,
      words: words,
      visible: widget.visible,
      span: words.isEmpty
          ? null
          : widget.look.deckSpan(at, lyricSweepRange(words)),
      runsStill: widget.look.deckClocksStill,
      builder: (context, position, range, onRolls) => _page(
        context,
        at: at,
        sung: sung,
        shown: shown,
        words: words,
        reading: reading,
        translation: translation,
        position: position,
        range: range,
        onRolls: onRolls,
      ),
    );
  }

  Widget _page(
    BuildContext context, {
    required int at,
    required LyricLine? sung,
    required String? shown,
    required List<LyricWord> words,
    required LineReading? reading,
    required LineTranslation translation,
    required ValueListenable<Duration>? position,
    required LyricRange? range,
    required ValueChanged<bool> onRolls,
  }) {
    final lines = widget.lyrics.lines;
    final scaler = MediaQuery.textScalerOf(context);
    final row = (scaler.scale(_nextRow) - 1e-6).ceilToDouble();
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final next = Theme.of(context).textTheme.bodyLarge!.copyWith(
      fontSize: _nextSize,
      height: 1,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      // No fainter than what reads on a ground of the style's own.
      color: onSurface.withValues(
        alpha: math.max(
          .72,
          Theme.of(context).extension<LyricsDimFloor>()?.alpha ?? 0,
        ),
      ),
    );
    final layout = widget.layout;
    final view = widget.view;
    Widget line(LyricLine line) {
      // "Thay dòng" replaces every line that has a translation by now.
      final replaced = layout != null && layout.replace && view != null
          ? lineTranslationOf(line, view).text
          : null;
      final text =
          replaced ??
          widget.reading?.readingFor(line)?.shownText(line.text) ??
          line.text;
      final style = lyricsFace(next, text);
      return SizedBox(
        height: row,
        child: Text(
          text,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textDirection: replaced != null && layout!.rtl
              ? TextDirection.rtl
              : lyricDirectionOf(text),
          locale: replaced == null ? widget.locale : null,
          style: style,
          strutStyle: kRollStrut(style, row, scaler),
        ),
      );
    }

    final after = [
      if (!widget.big && !widget.look.deckHidesNext)
        ...lines.skip(at + 1).where((l) => !l.isGap).take(_nextLines),
    ];
    return KSungStack(
      limit: widget.room,
      reach: widget.room + widget.foot,
      gap: _gap,
      sung: sung == null
          ? _stretch(context, at)
          : _sung(
              context,
              key: ValueKey(at),
              at: at,
              sung: sung,
              shown: shown!,
              words: words,
              reading: reading,
              translation: translation,
              position: position,
              range: range!,
              onRolls: onRolls,
            ),
      after: [for (final l in after) line(l)],
      before:
          widget.big ||
              widget.look.deckHidesSung ||
              after.length == _nextLines ||
              at < 0
          ? const []
          : [
              for (final l in lines.take(at).toList().reversed)
                if (!l.isGap) line(l),
            ].take(_nextLines).toList(),
      fade: KGroundFade(moves: widget.moves),
    );
  }

  /// The dots and seconds of a long stretch without words, in the place of the
  /// sung line; the mark alone over a short one.
  Widget _stretch(BuildContext context, int at) {
    final stretch = lyricStretch(widget.lyrics.lines, at);
    var theme = Theme.of(context);
    // The dots take their ink from the floor of the lyrics views.
    final floor = theme.extension<LyricsDimFloor>();
    if (floor == null || floor.alpha < .82) {
      theme = theme.copyWith(
        extensions: [
          ...theme.extensions.values,
          LyricsDimFloor(.82, colour: floor?.colour),
        ],
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      heightFactor: 1,
      child: stretch == null
          ? LyricsGapMark(
              active: false,
              color: Theme.of(context).colorScheme.onSurface,
            )
          : Theme(
              data: theme,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: ChatGapContent(
                  // The seconds as large as four fifths of the sung words.
                  timeStyle: theme.textTheme.bodyMedium?.copyWith(
                    fontSize: (widget.big ? 16 : 23) * .8,
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.onSurface,
                  ),
                  end: stretch.end,
                  line: stretch.line,
                  phase: LyricPhase.current,
                ),
              ),
            ),
    );
  }

  Widget _sung(
    BuildContext context, {
    required Key key,
    required int at,
    required LyricLine sung,
    required String shown,
    required List<LyricWord> words,
    required LineReading? reading,
    required LineTranslation translation,
    required ValueListenable<Duration>? position,
    required LyricRange range,
    required ValueChanged<bool> onRolls,
  }) {
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    // What the sizes chosen for the full lyrics are, against the usual ones;
    // a low row does not take more than those.
    double chosen(double of, double usual) {
      final factor = of / usual;
      return widget.low && factor > 1 ? 1 : factor;
    }

    final translated = chosen(
      ref.watch(translationSizeProvider).translation,
      TranslationSize.medium.translation,
    );
    final readingSize = ref.watch(readingSizeProvider);
    final read = chosen(readingSize.lineScale, ReadingSize.medium.lineScale);
    final big = widget.big;
    final scaler = MediaQuery.textScalerOf(context);
    // At 17 the accents of large text are taller than its row.
    var size = big ? 16.0 : 23.0;
    // Large text has no room for a ball; its words still light by theirs.
    final ball = widget.look.deckBounces && !big && words.isNotEmpty;
    var row =
        scaler.scale(size) * (big ? 20 / 16 : (ball ? _ballRow : 30 / 23));
    // Two large rows of words have to fit where there is nothing else; in a
    // lower row the letters are smaller, so tails and accents stay in it.
    if (big && widget.room / 2 < row) {
      row = (widget.room / 2).floorToDouble();
      size *= row / 1.3 / scaler.scale(size);
    }
    final addedSize = big ? 14.0 : 16.0;
    final added = theme.textTheme.bodyLarge!.copyWith(
      height: 1.3,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
      color:
          theme.extension<LyricsDimFloor>()?.colour ??
          onSurface.withValues(alpha: .82),
    );
    final original = lyricsFace(
      added.copyWith(fontSize: 14 * read),
      reading?.text ?? sung.text,
    );
    // Large text gives the words one row where something stands with them.
    final beside =
        translation.text != null ||
        translation.pending ||
        (reading?.hasText ?? false);
    final still = MediaQuery.disableAnimationsOf(context);
    final look = widget.look;
    final unsung = look.unsung(lyricUnsungOnCover, theme.colorScheme);
    final ink = look.deckInk(theme.colorScheme);
    final glow = look.wordsGlow(theme.colorScheme);
    final over = !ball
        ? 0.0
        : math.max(
            0.0,
            _ballRoom - look.wordsTop(theme.colorScheme, widget.low),
          );
    Widget lined(Color accent, List<Shadow>? shadows, KSweepMark? mark) =>
        TranslatedLineText(
          original: sung.text,
          reading: reading,
          readingSize: readingSize,
          translation: translation,
          translationStyle: lyricsFace(
            added.copyWith(fontSize: addedSize * translated),
            translation.text ?? sung.text,
          ),
          originalStyle: original,
          readingStyle: original,
          // A skin with a ground of its own names the colour of readings.
          rubyColor:
              theme.extension<LyricsDimFloor>()?.colour ??
              (ink ?? accent).withValues(alpha: .82),
          shadows: shadows,
          locale: widget.locale,
          originalDirection: lyricDirectionOf(shown),
          textAlign: TextAlign.start,
          duration: Duration.zero,
          sweep: words.isEmpty
              ? null
              : (
                  words: sung.words,
                  // With animations off only a style that asks for the clock is
                  // told the words.
                  position: still && !look.deckClocksStill ? null : position,
                  unsung: unsung,
                  sung: onSurface,
                  atOnce: still || look.lightsWholeWords,
                  mark: mark,
                ),
          roll: LineRoll(
            limit: widget.room - over,
            position: position,
            range: range,
            // The next row is where the ball lands: it is in sight under the
            // sung one.
            wordsToTop: ball,
            most: {
              KRollKind.words: big && beside ? 1 : 2,
              KRollKind.translation: big ? 1 : 2,
              KRollKind.reading: 1,
              KRollKind.original: 1,
            },
            onRolls: onRolls,
          ),
        );
    // Held to what the page paints.
    Widget texts(Color accent, List<Shadow>? shadows) => !look.marksWord
        ? lined(accent, shadows, null)
        : KGroundColors<KSweepMark?>(
            resolve: (grounds) => look.wordMark(
              theme.colorScheme,
              unsung,
              grounds: grounds,
              words: ink ?? accent,
            ),
            builder: (_, mark) => lined(accent, shadows, mark),
          );
    return KGroundAccent(
      key: key,
      veils: look.veils,
      seed: look.deckSeed(theme.colorScheme),
      least: codeTextContrast,
      unsung: unsung,
      builder: (context, accent) {
        final lined_ = DefaultTextStyle.merge(
          style: lyricsFace(
            theme.textTheme.bodyLarge!.copyWith(
              fontSize: size,
              height: row / scaler.scale(size),
              fontWeight: FontWeight.w700,
              letterSpacing: 0,
              color: ink ?? accent,
            ),
            shown,
          ),
          child: glow == null
              ? texts(accent, null)
              : WhenPassed(
                  clock: still && !look.deckClocksStill ? null : position,
                  end: lyricSweepRange(sung.words)?.to ?? Duration.zero,
                  builder: (passed) => texts(accent, passed ? [glow] : null),
                ),
        );
        if (!ball) return lined_;
        // A translation in the place of the words has no times of its own.
        final replaced = translation.replace && translation.text != null;
        return look.deckSung(
          context,
          index: at,
          clock: still || replaced ? null : position,
          accent: accent,
          child: Padding(
            padding: EdgeInsets.only(top: over),
            child: lined_,
          ),
        );
      },
    );
  }
}
