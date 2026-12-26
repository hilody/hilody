import 'package:flutter/foundation.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../media/domain/track_art.dart';
import '../../media/domain/track_id.dart';
import '../../text/domain/line_reading.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_display_prefs.dart';
import '../domain/reading/reading_prefs.dart';
import '../domain/translation/translation_size.dart';
import 'lyric_clock.dart' show LyricRange;
import 'lyric_sweep.dart';
import 'lyrics_gap_mark.dart';
import 'lyrics_text_styles.dart';
import 'style/lyric_rows.dart';
import 'style/lyrics_style_look.dart';
import 'reading/reading_text_styles.dart';
import 'translation/line_translation.dart';
import 'translation/translated_line_text.dart';
import 'translation/translation_text_styles.dart';

/// What a line of the view low on the Now Playing deck is given besides: its
/// texts keep within [limit] and roll, over [range].
class LyricsLineDeck {
  const LyricsLineDeck({
    required this.limit,
    required this.range,
    required this.position,
    required this.onRolls,
    required this.translationSize,
    required this.readingSize,
    required this.low,
    required this.rtlRight,
  });

  final double limit;
  final LyricRange range;

  /// Where the track is, with animations off too.
  final ValueListenable<Duration>? position;
  final ValueChanged<bool> onRolls;

  /// Font sizes of the rows added under the words.
  final double translationSize;
  final double readingSize;

  /// A low row drops what only spaces the rows out.
  final bool low;

  /// A right to left line stands on the right.
  final bool rtlRight;
}

/// One line of synced lyrics, line [index] of its list. Every built line
/// listens to the one [active] index and rebuilds only when it becomes or
/// stops being the current line, never on a position tick: a line change
/// rebuilds two lines (in a style that marks sung lines, also the lines jumped
/// over).
/// Pressing it seeks to the line. A timed blank line is a gap (three music
/// notes). Its own repaint boundary keeps a scroll past it, or
/// a neighbour changing style, from laying the text out again.
class LyricsLine extends StatefulWidget {
  const LyricsLine({
    super.key,
    required this.index,
    required this.line,
    required this.active,
    required this.onTap,
    required this.size,
    required this.dim,
    required this.align,
    this.translation,
    this.translationSize = TranslationSize.medium,
    this.reading,
    this.readingSize = ReadingSize.medium,
    this.locale,
    this.look = plainLyricsLook,
    this.art = TrackArt.none,
    this.bubbleMax = _anyWidth,
    this.trackId,
    this.column = double.infinity,
    this.replies = false,
    this.nextRuby = false,
    this.clock,
    this.unsung = lyricUnsung,
    this.deck,
  });

  static double _anyWidth({required bool big}) => double.infinity;

  final int index;
  final LyricLine line;

  /// Index of the current line of the list, -1 for none.
  final ValueListenable<int> active;
  final VoidCallback onTap;
  final double size;
  final LyricsDim dim;
  final LyricsAlign align;

  /// What the line shows of its translation; null while translation is off.
  final LineTranslation? translation;

  /// Size of the translation line (setting `lyrics.translation.size`).
  final TranslationSize translationSize;

  /// Optional phonetic reading for this line (ruby and/or reading line).
  final LineReading? reading;

  /// Size scale of reading lines and ruby annotations.
  final ReadingSize readingSize;

  /// Song script locale (`ja`, `zh`, `ko`) for CJK glyph selection.
  final Locale? locale;

  /// The view's lyrics style.
  final LyricsStyleLook look;

  /// Cover of the playing song and the widest a bubble may be.
  final TrackArt art;
  final double Function({required bool big}) bubbleMax;

  /// The track of the lyrics, and the width of the column of a style that
  /// sets its rows in one.
  final TrackId? trackId;
  final double column;

  /// Translations stand apart from their lines, as answers.
  final bool replies;

  /// The next row shown has readings above its words.
  final bool nextRuby;

  /// The position words are swept by; null sweeps nothing. A line with word
  /// times is wrapped whether it is the current one or not.
  final ValueListenable<Duration>? clock;

  /// Opacity of the unsung part of the current line.
  final double unsung;

  /// Null outside the deck.
  final LyricsLineDeck? deck;

  @override
  State<LyricsLine> createState() => _LyricsLineState();
}

class _LyricsLineState extends State<LyricsLine> {
  double? _builtSize;
  TranslationSize? _builtTrSize;
  ReadingSize? _builtReadingSize;
  late LyricPhase _phase = _phaseNow();

  /// Sung already: on the deck such a line rests on its last rows.
  late bool _sung = _sungNow();

  bool _sungNow() => widget.deck != null && widget.index < widget.active.value;

  bool get _current => _phase == LyricPhase.current;

  /// A style that does not mark sung lines only tells the sung one apart.
  LyricPhase _phaseNow() {
    final active = widget.active.value;
    if (active == widget.index) return LyricPhase.current;
    return widget.look.marksPast && widget.index < active
        ? LyricPhase.past
        : LyricPhase.upcoming;
  }

  @override
  void initState() {
    super.initState();
    widget.active.addListener(_onActive);
  }

  @override
  void didUpdateWidget(LyricsLine oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) {
      oldWidget.active.removeListener(_onActive);
      widget.active.addListener(_onActive);
    }
    _phase = _phaseNow();
    _sung = _sungNow();
  }

  @override
  void dispose() {
    widget.active.removeListener(_onActive);
    super.dispose();
  }

  void _onActive() {
    final phase = _phaseNow();
    final sung = _sungNow();
    if (phase != _phase || sung != _sung) {
      setState(() {
        _phase = phase;
        _sung = sung;
      });
    }
  }

  /// The translation that stands apart from the words.
  LyricReply? get _reply {
    final translation = widget.translation;
    final text = translation?.text;
    if (!widget.replies ||
        text == null ||
        translation!.replace ||
        widget.line.isGap) {
      return null;
    }
    return LyricReply(
      text: text,
      original: widget.reading?.shownText(widget.line.text) ?? widget.line.text,
      size: widget.size * widget.translationSize.translation,
      rtl: translation.rtl,
    );
  }

  /// The text of a line that is not a gap: original alone, with readings,
  /// and/or with its translation (under or replacing it).
  Widget _text(
    BuildContext context,
    TextStyle style,
    bool isCurrent,
    Duration duration,
  ) {
    final scale = widget.look.wordScale;
    // A style may set the words smaller; the rows added to them keep the
    // sizes they have in the list.
    final base = scale == 1 ? style : style.copyWith(fontSize: widget.size);
    // A translation that stands apart is not among the words.
    final translation = _reply == null ? widget.translation : null;
    final reading = widget.reading;
    final text = widget.line.text;
    // A style may recolour `onSurface` for the sung words only: the rows
    // added to the line are read from above that theme.
    final added = widget.look.tintsSungName && isCurrent
        ? this.context
        : context;
    final deck = widget.deck;
    var (direction, align) = lyricTextLayout(
      text,
      lyricsTextAlign(widget.align),
    );
    if (direction == TextDirection.rtl && (deck?.rtlRight ?? false)) {
      align = TextAlign.right;
    }
    final LyricSweep? sweep = widget.clock == null || widget.line.words.isEmpty
        ? null
        : (
            words: widget.line.words,
            position: isCurrent ? widget.clock : null,
            unsung: widget.unsung,
            sung: Theme.of(context).colorScheme.onSurface,
          );
    if (translation == null && reading == null && deck == null) {
      final plain = Text(
        text,
        style: widget.locale == null ? null : TextStyle(locale: widget.locale),
        locale: widget.locale,
        textDirection: direction,
        textAlign: align,
      );
      return sweep == null
          ? plain
          : sweptText(
              plain,
              spans: lyricSweepSpans(sweep.words),
              position: sweep.position,
              unsung: sweep.unsung,
            );
    }
    return TranslatedLineText(
      original: text,
      sweep: sweep,
      addedSung: Theme.of(added).colorScheme.onSurface,
      originalDirection: direction,
      originalAlign: align,
      translation: translation,
      translationStyle: translation == null
          ? null
          : _onDeck(
              lyricsTranslationStyle(
                added,
                line: base,
                current: isCurrent,
                dim: widget.dim,
                size: widget.translationSize,
              ),
              deck?.translationSize,
            ),
      originalStyle: translation == null
          ? null
          : lyricsReplacedOriginalStyle(
              added,
              line: base,
              current: isCurrent,
              dim: widget.dim,
              size: widget.translationSize,
            ),
      reading: reading,
      readingSize: widget.readingSize,
      readingStyle: reading == null
          ? null
          : _onDeck(
              lyricsReadingLineStyle(
                added,
                line: base,
                current: isCurrent,
                dim: widget.dim,
                size: widget.readingSize,
              ),
              deck?.readingSize,
            ),
      rubyColor: reading == null
          ? null
          : lyricsReadingColor(added, current: isCurrent, dim: widget.dim),
      locale: widget.locale,
      textAlign: lyricsTextAlign(widget.align),
      duration: duration,
      curve: KMotion.lyricStepCurve,
      hug: widget.look.hugsWords,
      rubyUp: 1 / scale,
      roll: deck == null ? null : _roll(deck),
    );
  }

  TextStyle _onDeck(TextStyle style, double? size) => size == null
      ? style
      : style.copyWith(fontSize: size, fontWeight: FontWeight.w600);

  /// A line not sung yet shows its first rows, a sung one its last, and the
  /// sung one those the voice is on.
  LineRoll _roll(LyricsLineDeck deck) => LineRoll(
    limit: deck.limit,
    range: deck.range,
    position: _current
        ? deck.position
        : _sung
        ? AlwaysStoppedAnimation(deck.range.to)
        : null,
    onRolls: deck.onRolls,
    rule: !deck.low,
  );

  @override
  Widget build(BuildContext context) {
    // Re-anchor at the final height. The next active-line notification
    // can rebuild this state without a widget update.
    final snap =
        _builtSize != null &&
        (_builtSize != widget.size ||
            _builtTrSize != widget.translationSize ||
            _builtReadingSize != widget.readingSize);
    _builtSize = widget.size;
    _builtTrSize = widget.translationSize;
    _builtReadingSize = widget.readingSize;
    final duration = snap || MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KMotion.lyricStep;
    return widget.look.row(
      context,
      LyricsRowParts(
        index: widget.index,
        line: widget.line,
        phase: _phase,
        dim: widget.dim,
        align: widget.align,
        size: widget.size,
        duration: duration,
        onTap: widget.onTap,
        words: (context) => _words(context, duration: duration),
        reply: _reply,
        replies: widget.replies,
        ruby: widget.reading?.hasRuby ?? false,
        nextRuby: widget.nextRuby,
        art: widget.art,
        bubbleMax: widget.bubbleMax,
        active: widget.active,
        trackId: widget.trackId,
        column: widget.column,
        translation: widget.translation,
        reading: widget.reading,
        readingSize: widget.readingSize,
        locale: widget.locale,
        clock: widget.clock,
        deck: widget.deck == null
            ? null
            : (
                low: widget.deck!.low,
                rtl:
                    widget.deck!.rtlRight &&
                    lyricDirectionOf(widget.line.text) == TextDirection.rtl,
              ),
      ),
    );
  }

  /// The words of the line (or the gap mark), styled from [context].
  Widget _words(BuildContext context, {required Duration duration}) {
    final isCurrent = _current;
    final style = lyricsLineStyle(
      context,
      size: widget.size * widget.look.wordScale,
      current: isCurrent,
      dim: widget.look.wordsDim(widget.dim),
    );
    return AnimatedDefaultTextStyle(
      style: style,
      duration: duration,
      curve: KMotion.lyricStepCurve,
      textAlign: lyricsTextAlign(widget.align),
      child: widget.line.isGap
          ? _Gap(
              active: isCurrent,
              centered: widget.align == LyricsAlign.center,
              label: AppLocalizations.of(context).lyricsGapLabel,
            )
          : _text(context, style, isCurrent, duration),
    );
  }
}

class _Gap extends StatelessWidget {
  const _Gap({
    required this.active,
    required this.centered,
    required this.label,
  });

  final bool active;
  final bool centered;
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = DefaultTextStyle.of(context).style.color ?? Colors.white;
    return Semantics(
      label: label,
      child: ExcludeSemantics(
        child: Align(
          alignment: centered ? Alignment.center : Alignment.centerLeft,
          child: LyricsGapMark(active: active, color: color),
        ),
      ),
    );
  }
}
