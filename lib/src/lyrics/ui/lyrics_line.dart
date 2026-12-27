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
import 'lyric_sweep.dart';
import 'lyrics_gap_mark.dart';
import 'lyrics_text_styles.dart';
import 'style/code_font.dart' show lyricsFace, lyricsFaceScale;
import 'style/lyric_rows.dart';
import 'style/lyrics_style_look.dart';
import 'style/lyrics_word_paint.dart';
import 'style/when_passed.dart';
import 'reading/reading_text_styles.dart';
import 'translation/line_translation.dart';
import 'translation/translated_line_text.dart';
import 'translation/translation_text_styles.dart';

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

  /// The words the line shows large.
  String get _shown => switch (widget.translation) {
    LineTranslation(:final text?, replace: true) => text,
    _ => widget.line.text,
  };

  /// [_text] with the glow of the style, which comes on once the line is sung
  /// to its end: earlier the sweep would cut it and show the unsung letters.
  Widget _glowing(
    BuildContext context,
    TextStyle style,
    bool isCurrent,
    Duration duration,
  ) {
    final glow = LyricsWordPaint.maybeOf(context)?.glow;
    if (glow == null) return _text(context, style, isCurrent, duration);
    return WhenPassed(
      clock: isCurrent ? widget.clock : null,
      end: lyricSweepRange(widget.line.words)?.to ?? Duration.zero,
      builder: (sung) => _text(
        context,
        style,
        isCurrent,
        duration,
        shadows: isCurrent && sung ? [glow] : null,
      ),
    );
  }

  /// [_marked] with the mark of the word being sung, held to what the page
  /// paints. A look that marks words wraps every line, so a line keeps its
  /// state as it becomes the sung one.
  Widget _text(
    BuildContext context,
    TextStyle style,
    bool isCurrent,
    Duration duration, {
    List<Shadow>? shadows,
  }) {
    Widget lined(KSweepMark? mark) =>
        _marked(context, style, isCurrent, duration, mark, shadows: shadows);
    if (!widget.look.marksWord) return lined(null);
    final scheme = Theme.of(context).colorScheme;
    return KGroundColors<KSweepMark?>(
      resolve: (grounds) => isCurrent
          ? widget.look.wordMark(
              scheme,
              widget.unsung,
              grounds: grounds,
              onLine: true,
            )
          : null,
      builder: (_, mark) => lined(mark),
    );
  }

  /// The text of a line that is not a gap: original alone, with readings,
  /// and/or with its translation (under or replacing it).
  Widget _marked(
    BuildContext context,
    TextStyle style,
    bool isCurrent,
    Duration duration,
    KSweepMark? mark, {
    List<Shadow>? shadows,
  }) {
    final scale = widget.look.wordScale;
    // A style may set the words smaller; the rows added to them keep the
    // sizes they have in the list.
    final face = lyricsFaceScale(style.fontFamily, _shown);
    final base = scale == 1
        ? style
        : style.copyWith(fontSize: widget.size * face);
    // The rows added to the words keep their height whatever theirs is.
    final small = base.copyWith(height: 1.3);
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
    if (deck?.rtl ?? false) {
      align = TextAlign.right;
    }
    final atOnce =
        widget.look.lightsWholeWords || MediaQuery.disableAnimationsOf(context);
    final LyricSweep? sweep = widget.clock == null || widget.line.words.isEmpty
        ? null
        : (
            words: widget.line.words,
            position: isCurrent ? widget.clock : null,
            unsung: widget.unsung,
            sung: Theme.of(context).colorScheme.onSurface,
            atOnce: atOnce,
            mark: mark,
          );
    final paint = LyricsWordPaint.maybeOf(context);
    final behind = paint?.behind;
    if (translation == null && reading == null && deck == null) {
      final plain = Text(
        text,
        style: widget.locale == null && shadows == null
            ? null
            : TextStyle(locale: widget.locale, shadows: shadows),
        locale: widget.locale,
        textDirection: direction,
        textAlign: align,
      );
      return sweptText(
        plain,
        spans: sweep == null
            ? const []
            : lyricSweepSpans(sweep.words, atOnce: atOnce),
        mark: sweep == null ? null : mark?.on(lyricSweepSpans(sweep.words)),
        position: sweep?.position,
        unsung: widget.unsung,
        behind: behind,
      );
    }
    return TranslatedLineText(
      original: text,
      sweep: sweep,
      behind: behind,
      shadows: shadows,
      addedSung: Theme.of(added).colorScheme.onSurface,
      originalDirection: direction,
      originalAlign: align,
      translation: translation,
      translationStyle: translation == null
          ? null
          : _onDeck(
              lyricsTranslationStyle(
                added,
                line: small,
                current: isCurrent,
                dim: widget.dim,
                size: widget.translationSize,
              ),
              deck?.translationSize,
              translation.text ?? text,
            ),
      originalStyle: translation == null
          ? null
          : lyricsReplacedOriginalStyle(
              added,
              line: small,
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
                line: small,
                current: isCurrent,
                dim: widget.dim,
                size: widget.readingSize,
              ),
              deck?.readingSize,
              reading.text ?? text,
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

  /// [style] at the [size] of the deck, as large as a skin's font sets [text].
  TextStyle _onDeck(TextStyle style, double? size, String text) => size == null
      ? style
      : lyricsFace(
          style.copyWith(
            fontSize: size,
            height: 1.3,
            fontWeight: FontWeight.w600,
          ),
          text,
        );

  /// A line not sung yet shows its first rows, a sung one its last, and the
  /// sung one those the voice is on.
  LineRoll _roll(LyricsLineDeck deck) => LineRoll(
    limit: deck.limit,
    range: deck.range,
    position: deck.positionFor(current: _current, sung: _sung),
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
        deck: widget.deck,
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
      text: _shown,
      height: widget.look.rowHeight,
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
          : _glowing(context, style, isCurrent, duration),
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
