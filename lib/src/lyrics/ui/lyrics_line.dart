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
import 'reading/reading_text_styles.dart';
import 'translation/line_translation.dart';
import 'translation/translated_line_text.dart';
import 'translation/translation_text_styles.dart';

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
/// rebuilds two lines. Pressing it seeks to the line. A timed blank line is a
/// gap (three music notes). Its own repaint boundary keeps a scroll past it, or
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
    this.clock,
    this.unsung = lyricUnsung,
  });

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
  late bool _current = _isCurrent();

  bool _isCurrent() => widget.active.value == widget.index;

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
    _current = _isCurrent();
  }

  @override
  void dispose() {
    widget.active.removeListener(_onActive);
    super.dispose();
  }

  void _onActive() {
    final current = _isCurrent();
    if (current != _current) setState(() => _current = current);
  }

  /// The text of a line that is not a gap: original alone, with readings,
  /// and/or with its translation (under or replacing it).
  Widget _text(
    BuildContext context,
    TextStyle style,
    bool isCurrent,
    Duration duration,
  ) {
    final translation = widget.translation;
    final reading = widget.reading;
    final text = widget.line.text;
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
      originalDirection: direction,
      originalAlign: align,
      translation: translation,
      translationStyle: translation == null
          ? null
          : lyricsTranslationStyle(
              context,
              line: style,
              current: isCurrent,
              dim: widget.dim,
              size: widget.translationSize,
            ),
      originalStyle: translation == null
          ? null
          : lyricsReplacedOriginalStyle(
              context,
              line: style,
              current: isCurrent,
              dim: widget.dim,
              size: widget.translationSize,
            ),
      reading: reading,
      readingSize: widget.readingSize,
      readingStyle: reading == null
          ? null
          : lyricsReadingLineStyle(
              context,
              line: style,
              current: isCurrent,
              dim: widget.dim,
              size: widget.readingSize,
            ),
      rubyColor: reading == null
          ? null
          : lyricsReadingColor(context, current: isCurrent, dim: widget.dim),
      locale: widget.locale,
      textAlign: lyricsTextAlign(widget.align),
      duration: duration,
      curve: KMotion.lyricStepCurve,
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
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
    final centered = widget.align == LyricsAlign.center;
    final isCurrent = _current;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final style = lyricsLineStyle(
      context,
      size: widget.size,
      current: isCurrent,
      dim: widget.dim,
    );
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
                child: AnimatedDefaultTextStyle(
                  style: style,
                  duration: duration,
                  curve: KMotion.lyricStepCurve,
                  textAlign: lyricsTextAlign(widget.align),
                  child: widget.line.isGap
                      ? _Gap(
                          active: isCurrent,
                          centered: centered,
                          label: l10n.lyricsGapLabel,
                        )
                      : _text(context, style, isCurrent, duration),
                ),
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
