import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../foundation/format/duration_clock.dart';
import '../../../playback/state/track_info_providers.dart';
import '../../domain/code_name.dart';
import '../../domain/lyric_speaker.dart';
import '../../domain/lyrics.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../../domain/reading/reading_prefs.dart';
import '../../domain/translation/translation_size.dart';
import '../../state/lyrics_settings.dart';
import '../../state/reading/reading_settings.dart';
import '../../state/translation/translation_settings.dart';
import '../lyric_sweep.dart';
import '../lyric_typing.dart';
import '../reading/reading_text_styles.dart' show toKRubySpans;
import 'chat_row.dart' show lyricGapSeconds;
import 'code_colors.dart';
import 'code_look.dart' show codeWordScale;
import 'lyric_rows.dart';
import 'lyrics_style_look.dart';

/// Finds the tinted box of a row (tests read it).
const Key codeRowKey = ValueKey('code-row');

/// Finds the eight cells of a stretch without words, and its caret.
const Key codeGapKey = ValueKey('code-gap');
const Key codeGapCaretKey = ValueKey('code-gap-caret');

/// Finds the number of a line.
const Key codeNumberKey = ValueKey('code-number');

/// The code font the app ships (pubspec.yaml).
const String codeFontFamily = 'HilodyMono';

/// Sizes against the line size, and the smallest of the code and the comments.
const double _codeScale = 0.56;
const double _codeMin = 13;
const double _commentScale = 0.56;
const double _commentMin = 14;

/// The code and the comments grow no further with large text.
const double _codeMaxTextScale = 1.3;

/// Height of a row of words, against their font size.
const double _rowHeight = 1.45;

const double _numberWidth = 40;

/// A letter the cut of the code font does not hold (tool/subset_code_font.sh).
final _foreignLetter = RegExp(
  r'(?![\u0041-\u007A\u00AA-\u017F\u01A0-\u01B0\u1E00-\u1EFF])\p{L}',
  unicode: true,
);

/// [style], or with the [app] font for a text the code font cannot write: the
/// list draws those letters with it, and a monospace one asked for first would
/// have the system pick its own.
TextStyle _writing(TextStyle style, String text, String? app) =>
    app != null && _foreignLetter.hasMatch(text)
    ? style.copyWith(fontFamily: app, fontFamilyFallback: const [])
    : style;
const EdgeInsets _rowPadding = EdgeInsets.only(right: 14, top: 3, bottom: 3);

/// Opacity of a sung line by its distance from the current one; one not sung
/// shows only while the user scrolls.
const List<double> _fadeLight = [1, 0.9, 0.8, 0.64, 0.58];
const double _browsed = 0.8;

/// Opacity of the unsung part of the sung line with the hint on.
const double codeHintUnsung = 0.72;

/// How a statement is laid out: its words beside the call, [hang]ing under
/// their first letter or all in [one] row, or [broken] onto rows of their own.
enum CodeShape { hang, one, broken }

/// The shape of a statement by the width of its [head], of the [whole] of it
/// in one row and of the [column]; [own]: the words ask for their own row
/// (right to left, or with readings above them). Taken from the whole line, so
/// it holds while the words are typed.
CodeShape codeShape({
  required double head,
  required double whole,
  required double column,
  bool own = false,
}) => own
    ? CodeShape.broken
    : head <= column * 0.24
    ? CodeShape.hang
    : whole <= column
    ? CodeShape.one
    : CodeShape.broken;

/// The words with the quote marks of the statement turned into the other pair,
/// on screen only: each stays one UTF-16 unit, so word times still hold.
String codeQuotes(String text) {
  var open = true;
  return text.replaceAllMapped(RegExp('["“”]'), (match) {
    final mark = switch (match[0]) {
      '“' => '“',
      '”' => '”',
      _ => open ? '“' : '”',
    };
    open = !open;
    return mark;
  });
}

/// Where the caret stands: [cell] in the coordinates of [sweep], which is in
/// [row]. [timed]: it follows the singer; else it only marks the end of the
/// line.
typedef CodeCaretMoved = void Function(
  int index,
  RenderBox sweep,
  Rect cell, {
  required RenderObject row,
  required bool timed,
});

/// The row of one line written as code.
class CodeRow extends ConsumerStatefulWidget {
  const CodeRow({
    super.key,
    required this.parts,
    required this.data,
    this.browsing,
    this.onCaret,
    this.pressable = true,
    this.awake = true,
    this.room = double.infinity,
  });

  final LyricsRowParts parts;
  final LyricRow data;

  /// Which way the sung line lies while the user has the scroll.
  final ValueListenable<KLocateSide>? browsing;

  /// Told where the caret of line `index` stands.
  final CodeCaretMoved? onCaret;

  /// A row of a list, which fades with the lines around it and seeks when
  /// pressed; else it stands as its phase says.
  final bool pressable;

  /// Somebody can see it: the caret may blink.
  final bool awake;

  /// The most height a row may take; what does not fit under its words is left
  /// out.
  final double room;

  @override
  ConsumerState<CodeRow> createState() => _CodeRowState();
}

class _CodeRowState extends ConsumerState<CodeRow> {
  _Blink? _blink;
  bool _hovered = false;
  bool _pressed = false;
  bool _focused = false;

  LyricsRowParts get _parts => widget.parts;

  bool get _current => _parts.phase == LyricPhase.current;

  @override
  void dispose() {
    _blink?.dispose();
    super.dispose();
  }

  /// The caret's blink: only the sung line has one, still with animations off.
  _Blink? _blinkNow(BuildContext context) {
    if (!_current) {
      _blink?.dispose();
      return _blink = null;
    }
    final blink = _blink ??= _Blink();
    blink.allowed =
        widget.awake &&
        !MediaQuery.disableAnimationsOf(context) &&
        TickerMode.valuesOf(context).enabled;
    return blink;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final translation = _parts.translation?.text;
    final original =
        _parts.reading?.shownText(_parts.line.text) ?? _parts.line.text;
    final label = _parts.line.isGap
        ? l10n.lyricsGapLabel
        : translation == null
        ? original
        : '$original, $translation';
    final browsing = widget.browsing;
    final blink = _blinkNow(context);
    final changes = Listenable.merge([_parts.active, ?browsing]);
    bool browsed() => (browsing?.value ?? KLocateSide.none) != KLocateSide.none;
    // A line nobody has sung yet is laid out whole and not shown.
    final upcoming = _parts.phase == LyricPhase.upcoming;

    Widget faded(Widget statement) {
      if (!widget.pressable) {
        return upcoming ? Opacity(opacity: 0, child: statement) : statement;
      }
      return ListenableBuilder(
        listenable: changes,
        child: statement,
        builder: (context, child) {
          var opacity = _opacity(browsed());
          if ((_hovered || _pressed) && !upcoming && opacity < _browsed) {
            opacity = _browsed;
          }
          return AnimatedOpacity(
            opacity: opacity,
            // A line that goes out of sight, as after a seek back, is gone at
            // once: a fade would show what is not typed yet.
            duration: opacity == 0 || _current
                ? Duration.zero
                : _parts.duration,
            curve: KMotion.lyricStepCurve,
            child: child,
          );
        },
      );
    }

    // The column the row, its hover, focus and taps are held to.
    Widget column(Widget child) => Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: KLyricsMetrics.codeMaxColumn,
        ),
        child: child,
      ),
    );

    // Built once here: a line change only turns the opacity of its words.
    Widget content = KGroundAccent(
      builder: (context, accent) {
        final scheme = Theme.of(context).colorScheme;
        return KGroundColors<CodeColors>(
          resolve: (grounds) => codeColors(
            scheme,
            accent: accent,
            grounds: grounds,
            phase: _parts.phase,
            dim: _parts.dim,
          ),
          builder: (context, colors) =>
              _content(context, accent, colors, blink, faded),
        );
      },
    );
    if (!widget.pressable) {
      return column(
        Semantics(
          container: true,
          label: _parts.line.isGap ? null : label,
          child: ExcludeSemantics(child: content),
        ),
      );
    }

    final onSurface = Theme.of(context).colorScheme.onSurface;
    return RepaintBoundary(
      child: column(
        Semantics(
          container: true,
          button: true,
          selected: _current,
          label: label,
          onTap: _parts.onTap,
          onTapHint: l10n.lyricsSeekHint(formatClock(_parts.line.time)),
          child: ExcludeSemantics(
            child: ListenableBuilder(
              listenable: changes,
              child: content,
              // A line nobody can see takes no tap; a screen reader's still
              // does.
              builder: (context, child) => InkWell(
                onTap: !upcoming || browsed() ? _parts.onTap : null,
                excludeFromSemantics: true,
                hoverColor: onSurface.withValues(alpha: .08),
                highlightColor: onSurface.withValues(alpha: .16),
                onHover: (on) => setState(() => _hovered = on),
                onHighlightChanged: (on) => setState(() => _pressed = on),
                onFocusChange: (on) => setState(() => _focused = on),
                child: DecoratedBox(
                  position: DecorationPosition.foreground,
                  decoration: BoxDecoration(
                    border: _focused
                        ? Border.all(
                            color: Theme.of(context).colorScheme.primary,
                            width: 2,
                          )
                        : null,
                  ),
                  child: child,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  double _opacity(bool browsed) {
    final distance = _parts.active.value - _parts.index;
    if (distance == 0) return 1;
    if (distance < 0) return browsed ? _browsed : 0;
    final faded = switch (_parts.dim) {
      LyricsDim.off => 1.0,
      LyricsDim.strong => codeFaintest,
      LyricsDim.light => _fadeLight[distance.clamp(0, _fadeLight.length - 1)],
    };
    return browsed && faded < _browsed ? _browsed : faded;
  }

  Widget _content(
    BuildContext context,
    Color accent,
    CodeColors colors,
    _Blink? blink,
    Widget Function(Widget) faded,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final scaler = MediaQuery.textScalerOf(context);
    final big = scaler.scale(10) > 10 * _codeMaxTextScale;
    final base = theme.textTheme.bodyLarge!;
    final app = base.fontFamily;
    final style = TextStyle(
      fontFamily: codeFontFamily,
      fontFamilyFallback: [?app],
      letterSpacing: 0,
      fontWeight: FontWeight.w400,
      color: colors.code,
      locale: _parts.locale,
    );
    // Large text grows the code less than the words.
    double capped(double size) {
      final scaled = scaler.scale(size);
      final cap = size * _codeMaxTextScale;
      return scaled > cap ? size * cap / scaled : size;
    }

    final codeSize = capped(
      (_parts.size * _codeScale).clamp(_codeMin, double.infinity),
    );
    // At the medium of the user's own sizes.
    final commentBase = (_parts.size * _commentScale).clamp(
      _commentMin,
      double.infinity,
    );
    final number = style.copyWith(
      fontSize: capped(12),
      color: _current ? scheme.onSurface : scheme.onSurfaceVariant,
    );
    final comment = style.copyWith(
      fontSize: capped(commentBase),
      height: 1.4,
      fontWeight: FontWeight.w500,
      color: colors.comment,
    );

    final row = Padding(
      padding: big
          ? _rowPadding.add(const EdgeInsets.only(left: 18))
          : _rowPadding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!big)
            SizedBox(
              width: _numberWidth,
              child: Padding(
                padding: const EdgeInsets.only(right: 12, top: 4),
                child: Text(
                  '${_parts.index + 1}',
                  key: codeNumberKey,
                  textAlign: TextAlign.right,
                  maxLines: 1,
                  softWrap: false,
                  style: number,
                ),
              ),
            ),
          Expanded(
            child: faded(
              _parts.line.isGap
                  ? _gap(context, comment, accent, blink)
                  : _statement(
                      context,
                      style: style,
                      codeSize: codeSize,
                      comment: comment,
                      commentAt: (ratio) => capped(commentBase * ratio),
                      colors: colors,
                      accent: accent,
                      blink: blink,
                      column: _columnWidth(big: big),
                      big: big,
                    ),
            ),
          ),
        ],
      ),
    );
    return DecoratedBox(
      key: codeRowKey,
      decoration: _current
          ? BoxDecoration(
              color: accent.withValues(alpha: codeBandAlpha),
              border: Border(left: BorderSide(color: accent, width: 3)),
            )
          : const BoxDecoration(),
      child: row,
    );
  }

  double _columnWidth({required bool big}) =>
      _parts.column - _rowPadding.horizontal - (big ? 18 : _numberWidth);

  /// A stretch without words: eight cells that fill and the seconds left. One
  /// too short to count is an empty row.
  Widget _gap(
    BuildContext context,
    TextStyle comment,
    Color accent,
    _Blink? blink,
  ) {
    final end = widget.data.gapEnd;
    final height = _parts.size * codeWordScale * _rowHeight;
    return ConstrainedBox(
      constraints: BoxConstraints(minHeight: height),
      child: end == null
          ? null
          : Align(
              alignment: AlignmentDirectional.centerStart,
              child: _CodeGap(
                end: end,
                line: _parts.line,
                phase: _parts.phase,
                style: comment,
                accent: accent,
                caret: blink,
              ),
            ),
    );
  }

  Widget _statement(
    BuildContext context, {
    required TextStyle style,
    required double codeSize,
    required TextStyle comment,
    required double Function(double ratio) commentAt,
    required CodeColors colors,
    required Color accent,
    required _Blink? blink,
    required double column,
    required bool big,
  }) {
    final trackId = _parts.trackId;
    final info = trackId == null
        ? null
        : ref.watch(trackInfoProvider(trackId)).value;
    final name = codeName(
      lyricSpeaker(
        title: info?.title ?? '',
        artist: info?.artist,
        artists: info?.artists ?? const [],
      ),
    );
    // The call goes by the words as sung, whatever is shown for them.
    final call = codeFunction(_parts.line.text);
    final reading = _parts.reading;
    final translation = _parts.translation;
    final translated = translation?.text;
    final replace = translated != null && translation!.replace;
    final original = reading?.shownText(_parts.line.text) ?? _parts.line.text;
    final text = codeQuotes(replace ? translated : original);
    final ruby = !replace && reading != null && reading.hasRuby
        ? toKRubySpans(reading.ruby)
        : const <KRubySpan>[];
    // A translation has no word times of its own.
    final words = replace
        ? const <LyricWord>[]
        : lyricShownWords(_parts.line.words, _parts.line.text, original);
    final direction = lyricDirectionOf(text);
    final rtl = direction == TextDirection.rtl;

    final small = style.copyWith(fontSize: codeSize);
    final app = Theme.of(context).textTheme.bodyLarge!.fontFamily;
    final lyric = _writing(style, text, app).copyWith(
      fontSize: _parts.size * codeWordScale,
      height: _rowHeight,
      fontWeight: FontWeight.w700,
      color: colors.words,
    );
    final quote = style.copyWith(
      fontSize: lyric.fontSize,
      height: _rowHeight,
      color: colors.code,
    );
    final head = TextSpan(
      style: small.copyWith(height: lyric.fontSize! * _rowHeight / codeSize),
      children: [
        TextSpan(
          text: name,
          style: _writing(
            TextStyle(color: colors.name, fontWeight: FontWeight.w500),
            name,
            app,
          ),
        ),
        const TextSpan(text: '.'),
        TextSpan(
          text: call,
          style: TextStyle(color: colors.call, fontWeight: FontWeight.w500),
        ),
        const TextSpan(text: '('),
      ],
    );
    const close = ');';

    // The words and, on their row, what closes them: the statement too, unless
    // it takes a row of its own.
    final own = rtl || ruby.isNotEmpty;
    final ending = own ? '"' : '"$close';
    final spans = lyricTypedSpans('$text$ending', words, ruby: ruby);
    final hint = ref.watch(lyricsHintProvider);
    // The row that closes a statement of its own row is typed when the last
    // word ends, and the caret goes there with it.
    final end = spans.isEmpty ? Duration.zero : spans.last.end;
    final timed =
        words.isNotEmpty &&
        _parts.clock != null &&
        !MediaQuery.disableAnimationsOf(context);
    Widget swept(
      Widget child, {
      required List<KSweepSpan> spans,
      List<KRubySpan> ruby = const [],
      bool closing = false,
    }) => KTextSweep(
      // Anew as it becomes the sung one, so its dimming is there at once.
      key: ValueKey(_current),
      spans: spans,
      position: _current ? _parts.clock : null,
      unsung: hint ? codeHintUnsung : 0,
      ruby: ruby,
      caret: blink == null
          ? null
          : _caretOf(
              blink,
              accent,
              lyric.fontSize!,
              timed: timed,
              end: own ? end : null,
              closing: closing,
            ),
      child: child,
    );
    final closingQuote = TextSpan(text: '"', style: quote);
    // The words as one row draws them: what is measured is what is drawn.
    final sentence = TextSpan(
      style: lyric,
      children: [
        TextSpan(text: text),
        closingQuote,
        if (!own) TextSpan(text: close, style: small.copyWith(height: null)),
      ],
    );
    final sung = swept(
      spans: spans,
      ruby: ruby,
      ruby.isNotEmpty
          ? KRubyText(
              text,
              spans: ruby,
              style: lyric,
              readingScale: _parts.readingSize.lineScale / codeWordScale,
              rubyColor: colors.code,
              locale: _parts.locale,
              textDirection: direction,
              trailing: closingQuote,
            )
          : Text.rich(
              sentence,
              locale: _parts.locale,
              textDirection: direction,
            ),
    );
    final opening = Text('"', style: quote);
    final headText = Text.rich(head, maxLines: 1, softWrap: false);

    final shape = codeShape(
      head: _width(context, head),
      whole:
          _width(context, head) +
          _width(context, TextSpan(text: '"', style: quote)) +
          _width(context, sentence),
      column: column,
      own: own,
    );
    final lines = switch (shape) {
      CodeShape.hang || CodeShape.one => <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.baseline,
          textBaseline: TextBaseline.alphabetic,
          children: [
            headText,
            opening,
            Flexible(child: sung),
          ],
        ),
      ],
      CodeShape.broken => <Widget>[
        Text.rich(
          TextSpan(style: const TextStyle(height: 1.5), children: [head]),
        ),
        Padding(
          padding: EdgeInsetsDirectional.only(
            start: rtl || big ? 0 : lyric.fontSize!,
          ),
          child: Row(
            textDirection: direction,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              opening,
              Flexible(child: sung),
            ],
          ),
        ),
        if (own)
          swept(
            Text(close, style: small),
            spans: [
              KSweepSpan(start: end, end: end, from: 0, to: close.length),
            ],
            closing: true,
          ),
      ],
    };

    final translationSize = ref.watch(translationSizeProvider);
    final readingSize = ref.watch(readingSizeProvider);
    const medium = TranslationSize.medium;
    Widget commented(String text, double ratio) => Text.rich(
      TextSpan(
        style: _writing(
          comment,
          text,
          app,
        ).copyWith(fontSize: commentAt(ratio)),
        children: [
          const TextSpan(text: '// '),
          TextSpan(text: text),
        ],
      ),
      // Under right to left words they stand on their side.
      textAlign: rtl ? TextAlign.right : null,
    );
    final readingText = reading != null && reading.hasText
        ? reading.text
        : null;
    final indent = shape == CodeShape.hang
        ? _width(context, head)
        : shape == CodeShape.broken && !rtl && !big
        ? lyric.fontSize!
        : 0.0;
    final comments = [
      if (replace)
        commented(
          original,
          translationSize.replacedOriginal / medium.replacedOriginal,
        ),
      if (readingText != null)
        commented(
          readingText,
          readingSize.lineScale / ReadingSize.medium.lineScale,
        ),
      if (!replace && translated != null)
        commented(translated, translationSize.translation / medium.translation),
    ];
    return KWholeRows(
      limit: widget.room - _rowPadding.vertical,
      children: [
        Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: lines,
        ),
        if (comments.isNotEmpty)
          Padding(
            padding: EdgeInsetsDirectional.only(start: indent, bottom: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: comments,
            ),
          ),
      ],
    );
  }

  double _width(BuildContext context, InlineSpan span) {
    final painter = TextPainter(
      text: span,
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  KSweepCaret _caretOf(
    _Blink blink,
    Color color,
    double size, {
    required bool timed,
    required Duration? end,
    required bool closing,
  }) => KSweepCaret(
    on: end == null
        ? blink
        : _CaretSide(blink, _parts.clock, end, closing: closing),
    paint: (canvas, cell, direction) => canvas.drawRect(
      Rect.fromLTWH(
        direction == TextDirection.rtl ? cell.left - 4 : cell.left + 1,
        cell.top + cell.height * .08,
        3,
        cell.height * .84,
      ),
      Paint()..color = color,
    ),
    moved: (sweep, cell) {
      // The list and the card follow the words.
      if (!mounted || !_current || closing) return;
      blink.moved();
      widget.onCaret?.call(
        _parts.index,
        sweep,
        cell,
        row: context.findRenderObject()!,
        timed: timed,
      );
    },
  );
}

/// The blink of the caret on one side of [end]: on the row that closes the
/// statement when [closing], else on the words. Both repaint as the time
/// passes it, and read it then.
class _CaretSide implements ValueListenable<bool> {
  const _CaretSide(this.blink, this.clock, this.end, {required this.closing});

  final ValueListenable<bool> blink;
  final ValueListenable<Duration>? clock;
  final Duration end;
  final bool closing;

  @override
  bool get value {
    final at = clock?.value;
    return blink.value && (at == null || at >= end) == closing;
  }

  @override
  void addListener(VoidCallback listener) => blink.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => blink.removeListener(listener);
}

/// Turns the caret while it stands: not while it moves along.
class _Blink extends ValueNotifier<bool> {
  _Blink() : super(true) {
    _lifecycle = AppLifecycleListener(onStateChange: (_) => _run());
  }

  /// How long the caret holds after a move, then each half of its blink.
  static const _rest = Duration(milliseconds: 400);
  static const _half = Duration(milliseconds: 530);

  late final AppLifecycleListener _lifecycle;
  Timer? _timer;
  bool _allowed = false;
  bool _disposed = false;

  set allowed(bool allowed) {
    if (allowed == _allowed) return;
    _allowed = allowed;
    // Called from build: the value only changes off it.
    if (allowed) {
      _run();
    } else {
      _timer?.cancel();
      _timer = null;
      // Stopped in the dark half, it has to show again.
      SchedulerBinding.instance.addPostFrameCallback((_) {
        if (!_disposed && !_allowed) value = true;
      });
    }
  }

  void moved() {
    value = true;
    _timer?.cancel();
    _timer = null;
    _run();
  }

  void _run() {
    if (!_allowed || !SchedulerBinding.instance.framesEnabled) {
      _timer?.cancel();
      _timer = null;
      return;
    }
    _timer ??= Timer(_rest, () {
      value = false;
      _timer = Timer.periodic(_half, (_) => value = !value);
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    _lifecycle.dispose();
    super.dispose();
  }
}

/// Eight cells and the seconds of a stretch without words.
class _CodeGap extends ConsumerWidget {
  const _CodeGap({
    required this.end,
    required this.line,
    required this.phase,
    required this.style,
    required this.accent,
    required this.caret,
  });

  /// Blinks after the seconds of the stretch being sung.
  final ValueListenable<bool>? caret;

  final Duration end;
  final LyricLine line;
  final LyricPhase phase;
  final TextStyle style;
  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final (:total, :left) = lyricGapSeconds(
      ref,
      start: line.time,
      end: end,
      running: phase == LyricPhase.current,
    );
    final filled = switch (phase) {
      LyricPhase.past => 8,
      LyricPhase.upcoming => 0,
      LyricPhase.current => 8 * (total - left) ~/ total,
    };
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          const TextSpan(text: '// '),
          // One drawing: cells of their own would each land on the pixels in
          // their own way.
          WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: CustomPaint(
              key: codeGapKey,
              size: const Size(8 * _Cells.step - _Cells.gap, _Cells.side),
              painter: _Cells(filled, accent, style.color!),
            ),
          ),
          if (phase == LyricPhase.current)
            TextSpan(
              text: ' ${l10n.lyricsChatGapLeft(left)}',
              style: _writing(
                style,
                l10n.lyricsChatGapLeft(left),
                Theme.of(context).textTheme.bodyLarge!.fontFamily,
              ),
            ),
          if (caret != null)
            WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: CustomPaint(
                key: codeGapCaretKey,
                size: Size(5, style.fontSize! * 1.2),
                painter: _Bar(caret!, accent),
              ),
            ),
        ],
      ),
    );
  }
}

/// The eight cells, the first [filled] of them full.
class _Cells extends CustomPainter {
  const _Cells(this.filled, this.fill, this.line);

  static const double side = 9;
  static const double gap = 4;
  static const double step = side + gap;

  final int filled;
  final Color fill;
  final Color line;

  @override
  void paint(Canvas canvas, Size size) {
    for (var i = 0; i < 8; i++) {
      final cell = Rect.fromLTWH(i * step, 0, side, side);
      canvas.drawRect(
        i < filled ? cell : cell.deflate(0.5),
        Paint()
          ..color = i < filled ? fill : line
          ..style = i < filled ? PaintingStyle.fill : PaintingStyle.stroke,
      );
    }
  }

  @override
  bool shouldRepaint(_Cells old) =>
      old.filled != filled || old.fill != fill || old.line != line;
}

/// The caret after the seconds.
class _Bar extends CustomPainter {
  _Bar(this.on, this.color) : super(repaint: on);

  final ValueListenable<bool> on;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (!on.value) return;
    canvas.drawRect(
      Rect.fromLTWH(size.width - 3, 0, 3, size.height),
      Paint()..color = color,
    );
  }

  @override
  bool shouldRepaint(_Bar old) => old.on != on || old.color != color;
}
