import 'package:flutter/foundation.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../l10n/gen/app_localizations.dart';
import '../../foundation/format/duration_clock.dart';
import '../../text/domain/line_reading.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_display_prefs.dart';
import '../domain/reading/reading_prefs.dart';
import '../domain/translation/translation_size.dart';
import 'lyric_sweep.dart';
import 'lyrics_gap_mark.dart';
import 'lyrics_text_styles.dart';
import 'style/chat_layout.dart';
import 'style/chat_row.dart';
import 'style/route_row.dart';
import 'reading/reading_text_styles.dart';
import 'translation/line_translation.dart';
import 'translation/translated_line_text.dart';
import 'translation/translation_text_styles.dart';

/// Size of the words in a chat bubble, against the line size.
const double _bubbleScale = 0.8;

/// Scale of the current line.
const double _currentScale = 1.02;

/// Horizontal room a line keeps inside its hover shape; the view takes it
/// off its own side padding so the text lines up with the area's margin.
const double lyricsLineInset = KSpace.x3;

/// Opacity of the `onSurface` fill behind the current line.
const double _fillAlpha = 0.08;

/// Finds the fill of a line (tests read its decoration).
const Key lyricsLineFillKey = ValueKey('lyrics-line-fill');

/// One line of synced lyrics, line [index] of its list. Every built line
/// listens to the one [active] index and rebuilds only when it becomes or
/// stops being the current line, never on a position tick: a line change
/// rebuilds two lines (in the chat and route styles, also the lines jumped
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
    this.chat,
    this.chatLine,
    this.route = false,
    this.nextRuby = false,
    this.clock,
    this.unsung = lyricUnsung,
  }) : assert((chat != null || route) == (chatLine != null));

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

  /// Set for the two-sided chat style, with what stands around this line.
  final ChatStyle? chat;
  final ChatLine? chatLine;

  /// The line is a station of the route style.
  final bool route;

  /// The next row of the route style has readings above its words.
  final bool nextRuby;

  /// The position words are swept by; null sweeps nothing. A line with word
  /// times is wrapped whether it is the current one or not.
  final ValueListenable<Duration>? clock;

  /// Opacity of the unsung part of the current line.
  final double unsung;

  @override
  State<LyricsLine> createState() => _LyricsLineState();
}

class _LyricsLineState extends State<LyricsLine> {
  double? _builtSize;
  TranslationSize? _builtTrSize;
  ReadingSize? _builtReadingSize;
  late LyricPhase _phase = _phaseNow();

  bool get _current => _phase == LyricPhase.current;

  /// The plain list only tells the sung line from the others.
  LyricPhase _phaseNow() {
    final active = widget.active.value;
    if (active == widget.index) return LyricPhase.current;
    return widget.chatLine != null && widget.index < active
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
  }

  @override
  void dispose() {
    widget.active.removeListener(_onActive);
    super.dispose();
  }

  void _onActive() {
    final phase = _phaseNow();
    if (phase != _phase) setState(() => _phase = phase);
  }

  /// The translation that gets a bubble of its own.
  ChatReply? get _reply {
    final translation = widget.translation;
    final text = translation?.text;
    if (!(widget.chat?.replies ?? false) ||
        text == null ||
        translation!.replace ||
        widget.line.isGap) {
      return null;
    }
    return ChatReply(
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
    final chat = widget.chat != null;
    // In a bubble the line is set smaller; the rows added to it keep the
    // sizes they have in the list.
    final base = chat ? style.copyWith(fontSize: widget.size) : style;
    // A translation that answers is not inside the line's bubble.
    final translation = _reply == null ? widget.translation : null;
    final reading = widget.reading;
    final text = widget.line.text;
    // The sung station recolours `onSurface` with the accent, for its name
    // only: the rows added to the line are read from above that theme.
    final added = widget.route && isCurrent ? this.context : context;
    final (direction, align) = lyricTextLayout(
      text,
      lyricsTextAlign(widget.align),
    );
    final LyricSweep? sweep = widget.clock == null || widget.line.words.isEmpty
        ? null
        : (
            words: widget.line.words,
            position: isCurrent ? widget.clock : null,
            unsung: widget.unsung,
            sung: Theme.of(context).colorScheme.onSurface,
          );
    if (translation == null && reading == null) {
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
          : lyricsTranslationStyle(
              added,
              line: base,
              current: isCurrent,
              dim: widget.dim,
              size: widget.translationSize,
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
          : lyricsReadingLineStyle(
              added,
              line: base,
              current: isCurrent,
              dim: widget.dim,
              size: widget.readingSize,
            ),
      rubyColor: reading == null
          ? null
          : lyricsReadingColor(added, current: isCurrent, dim: widget.dim),
      locale: widget.locale,
      textAlign: lyricsTextAlign(widget.align),
      duration: duration,
      curve: KMotion.lyricStepCurve,
      hug: chat,
      rubyUp: chat ? 1 / _bubbleScale : 1,
    );
  }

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
    if (widget.route) {
      return RouteRow(
        data: widget.chatLine!,
        line: widget.line,
        phase: _phase,
        dim: widget.dim,
        align: widget.align,
        size: widget.size,
        ruby: widget.reading?.hasRuby ?? false,
        nextRuby: widget.nextRuby,
        duration: duration,
        onTap: widget.onTap,
        words: (context) => _words(context, duration: duration),
      );
    }
    final chat = widget.chat;
    if (chat == null) {
      return _listShell(
        context,
        duration: duration,
        child: _words(context, duration: duration),
      );
    }
    return ChatRow(
      data: widget.chatLine!,
      style: chat,
      line: widget.line,
      phase: _phase,
      dim: widget.dim,
      align: widget.align,
      duration: duration,
      onTap: widget.onTap,
      words: (context) => _words(context, duration: duration),
      reply: _reply,
    );
  }

  /// The words of the line (or the gap mark), styled from [context].
  Widget _words(BuildContext context, {required Duration duration}) {
    final isCurrent = _current;
    final chat = widget.chat != null;
    // In a bubble the dim floor alone says how faint a line that is not sung
    // is, so every setting starts from the faintest the floor raises.
    final style = lyricsLineStyle(
      context,
      size: chat ? widget.size * _bubbleScale : widget.size,
      current: isCurrent,
      dim: chat || widget.route ? LyricsDim.light : widget.dim,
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

  /// The row of the plain list around [child]: the pressable area, the fill
  /// behind the current line and its slight growth.
  Widget _listShell(
    BuildContext context, {
    required Duration duration,
    required Widget child,
  }) {
    final l10n = AppLocalizations.of(context);
    final centered = widget.align == LyricsAlign.center;
    final isCurrent = _current;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    return Padding(
      padding: const EdgeInsets.only(bottom: KSpace.x1),
      child: RepaintBoundary(
        child: Semantics(
          button: true,
          selected: isCurrent,
          onTapHint: l10n.lyricsSeekHint(formatClock(widget.line.time)),
          child: InkWell(
            onTap: widget.onTap,
            borderRadius: KRadius.md,
            // The padding is on every line, only the fill colour changes, so
            // a line keeps its height when it becomes current. The ink
            // (hover, press) paints under this translucent fill.
            child: AnimatedContainer(
              key: lyricsLineFillKey,
              duration: duration,
              curve: KMotion.lyricStepCurve,
              padding: const EdgeInsets.symmetric(
                horizontal: lyricsLineInset,
                vertical: KSpace.x2,
              ),
              decoration: BoxDecoration(
                borderRadius: KRadius.md,
                color: onSurface.withValues(alpha: isCurrent ? _fillAlpha : 0),
              ),
              child: AnimatedScale(
                scale: isCurrent ? _currentScale : 1,
                alignment: centered ? Alignment.center : Alignment.centerLeft,
                duration: duration,
                curve: KMotion.lyricStepCurve,
                child: child,
              ),
            ),
          ),
        ),
      ),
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
