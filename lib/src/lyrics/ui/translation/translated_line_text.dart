import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../text/domain/line_reading.dart';
import '../../domain/lyrics.dart';
import '../../domain/reading/reading_prefs.dart';
import '../../domain/reading/reading_sweep.dart';
import '../lyric_clock.dart' show LyricRange;
import '../lyric_sweep.dart';
import '../lyrics_text_styles.dart' show LyricsDimFloor;
import '../reading/reading_text_styles.dart';
import 'line_translation.dart';
import 'translation_placeholder.dart';

/// Space between stacked rows within a single lyric line.
const double _gap = 2;

/// Makes a [TranslatedLineText] keep within [limit]: its texts share the rows
/// there are and roll the ones they cannot show ([KRollRows]).
class LineRoll {
  const LineRoll({
    required this.limit,
    required this.position,
    required this.range,
    this.most = const {},
    this.onRolls,
    this.rule = true,
    this.wordsToTop = false,
  });

  /// The sung row of the words stands first, not after the row before it.
  final bool wordsToTop;

  /// Whether a line in a bubble keeps the rule over its translation.
  final bool rule;

  /// Most rows a kind of text may take; a kind not named takes all it can.
  final Map<KRollKind, int> most;

  final double limit;

  /// Where the track is; the words go by their marks while they are swept, any
  /// other text by the share of [range] that has passed.
  final ValueListenable<Duration>? position;
  final LyricRange range;

  /// See [KRollRows.onRolls].
  final ValueChanged<bool>? onRolls;

  double get passed {
    final at = position?.value;
    final length = (range.to - range.from).inMicroseconds;
    if (at == null || length <= 0) return 0;
    return ((at - range.from).inMicroseconds / length).clamp(0.0, 1.0);
  }
}

/// A lyric line with optional phonetic readings (ruby above text and/or a
/// reading line below) and optional translation (under the line or replacing
/// it).
///
/// Display order:
/// - Normal: ruby -> original (`displayText ?? original`) -> reading line ->
///   translation.
/// - Replace ("Thay dòng", when a translation is ready): small dim original
///   (without ruby) -> reading line at the same small size -> main translation.
///
/// Added rows keep one size and weight and animate only color with the active
/// line so line heights stay stable while playback advances.
class TranslatedLineText extends StatelessWidget {
  const TranslatedLineText({
    super.key,
    required this.original,
    this.translation,
    this.translationStyle,
    this.originalStyle,
    this.reading,
    this.readingStyle,
    this.readingSize = ReadingSize.medium,
    this.rubyColor,
    this.locale,
    this.sweep,
    this.addedSung,
    this.originalDirection,
    this.originalAlign,
    required this.textAlign,
    required this.duration,
    this.curve = KMotion.emphasized,
    this.hug = false,
    this.rubyUp = 1,
    this.roll,
    this.behind,
    this.shadows,
  }) : assert(
         translation == null ||
             (translationStyle != null && originalStyle != null),
         'translationStyle and originalStyle are required when translation is set',
       );

  final String original;
  final LineTranslation? translation;

  /// The translation under the original.
  final TextStyle? translationStyle;

  /// The small original above a replacing translation.
  final TextStyle? originalStyle;

  /// Optional phonetic reading (display text, ruby spans, reading line).
  final LineReading? reading;

  /// Style of the reading line under the original in normal mode.
  final TextStyle? readingStyle;

  /// Active reading size scale (used to size ruby at `0.84 * lineScale`).
  final ReadingSize readingSize;

  /// Color of ruby annotations above the original text.
  final Color? rubyColor;

  /// Song script locale (`ja`, `zh`, `ko`) applied to original text and ruby.
  final Locale? locale;

  final TextAlign textAlign;

  /// Sweeps the sung line word by word; null leaves it as it is.
  final LyricSweep? sweep;

  /// The full colour of swept ruby and added rows, where it is not the one of
  /// the words ([LyricSweep.sung]).
  final Color? addedSung;

  /// Direction and alignment of the original's own rows ([lyricTextLayout]).
  final TextDirection? originalDirection;
  final TextAlign? originalAlign;

  /// How long a colour change takes.
  final Duration duration;

  /// Style changes use [KMotion.emphasized] by default or
  /// [KMotion.lyricStepCurve] to match synced scrolling.
  final Curve curve;

  /// As narrow as the words, with a thin rule above the translation: for a
  /// line in a bubble.
  final bool hug;

  /// Scales ruby up where the line is set smaller than its readings.
  final double rubyUp;

  /// Null: every row is shown, as tall as it comes.
  final LineRoll? roll;

  /// Painted behind each row of the words; see `KTextSweep.behind`.
  final Color? behind;

  /// Of the letters of the words; see `TextStyle.shadows`.
  final List<Shadow>? shadows;

  Widget _added(
    String text,
    TextStyle style, {
    TextDirection? direction,
    TextAlign? align,
    Locale? locale,
    StrutStyle? strut,
  }) => AnimatedDefaultTextStyle(
    style: locale == null ? style : style.copyWith(locale: locale),
    duration: duration,
    curve: curve,
    textAlign: align ?? textAlign,
    child: Text(
      text,
      textDirection: direction,
      locale: locale,
      strutStyle: strut,
    ),
  );

  /// The line's words on [shown] of the original.
  List<LyricWord> _words(String shown) =>
      sweep == null ? const [] : lyricShownWords(sweep!.words, original, shown);

  /// [child] swept by [words]; as it is without any.
  Widget _swept(
    Widget child,
    List<LyricWord> words, [
    List<KRubySpan> rubySpans = const [],
    ValueChanged<double>? reached,
    Color? behind,
    KSweepMark? mark,
  ]) => sweptText(
    child,
    spans: lyricSweepSpans(words, atOnce: sweep?.atOnce ?? false),
    position: words.isEmpty ? null : sweep!.position,
    unsung: sweep?.unsung ?? lyricUnsung,
    ruby: rubySpans,
    reached: reached,
    behind: behind,
    mark: mark,
  );

  /// The mark of the sweep over [words], at their own times.
  KSweepMark? _mark(List<LyricWord> words) =>
      words.isEmpty ? null : sweep?.mark?.on(lyricSweepSpans(words));

  /// [color], or the full one for a swept row of the current line.
  Color? _sung(List<LyricWord> words, Color? color) =>
      words.isEmpty || sweep!.position == null
      ? color
      : addedSung ?? sweep!.sung;

  Widget _originalRow(
    String shown,
    List<KRubySpan> rubySpans, {
    StrutStyle? strut,
    ValueChanged<double>? reached,
  }) {
    // Rows of one height: the strut sets it, not the text's own.
    final height = strut == null ? null : 1.0;
    if (rubySpans.isEmpty) {
      return _swept(
        Text(
          shown,
          style: locale == null && height == null && shadows == null
              ? null
              : TextStyle(locale: locale, height: height, shadows: shadows),
          locale: locale,
          textDirection: originalDirection,
          textAlign: originalAlign,
          strutStyle: strut,
        ),
        _words(shown),
        const [],
        reached,
        behind,
        _mark(_words(shown)),
      );
    }
    final words = _words(shown);
    Widget ruby(Color? color) => KRubyText(
      shown,
      spans: rubySpans,
      readingScale: readingSize.lineScale * rubyUp,
      rubyColor: color,
      style: height == null && shadows == null
          ? null
          : TextStyle(height: height, shadows: shadows),
      strutStyle: strut,
      locale: locale,
      textDirection: originalDirection,
      textAlign: originalAlign ?? textAlign,
    );
    if (words.isEmpty) {
      return _swept(ruby(rubyColor), words, rubySpans, null, behind);
    }
    // A ruby colour does not animate by itself: a jump here would flash under
    // the sweep's fade.
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: _sung(words, rubyColor)),
      duration: duration,
      curve: curve,
      builder: (context, color, _) =>
          _swept(ruby(color), words, rubySpans, reached, behind, _mark(words)),
    );
  }

  /// A small row under or above the original, swept like it.
  Widget _smallRow(
    String text,
    TextStyle style,
    List<LyricWord> words, {
    TextDirection? direction,
    TextAlign? align,
    Locale? locale,
    StrutStyle? strut,
    ValueChanged<double>? reached,
  }) => _swept(
    _added(
      text,
      style.copyWith(
        color: _sung(words, style.color),
        height: strut == null ? null : 1,
      ),
      direction: direction,
      align: align,
      locale: locale,
      strut: strut,
    ),
    words,
    const [],
    reached,
  );

  @override
  Widget build(BuildContext context) =>
      roll == null ? _build(context, null) : _Rolled(this);

  Widget _build(BuildContext context, _RolledState? rolled) {
    final tr = translation;
    final trText = tr?.text;
    final waiting = (tr?.pending ?? false) && original.trim().isNotEmpty;
    final shownOriginal = reading?.shownText(original) ?? original;
    final rubySpans = reading != null && reading!.hasRuby
        ? toKRubySpans(reading!.ruby)
        : const <KRubySpan>[];
    final readingText = reading != null && reading!.hasText
        ? reading!.text
        : null;

    if (rolled == null && trText == null && !waiting && readingText == null) {
      return _originalRow(shownOriginal, rubySpans);
    }

    // A colour of the skin's own reads whole only.
    final ownColour =
        Theme.of(context).extension<LyricsDimFloor>()?.colour != null;
    final readingWords = readingText == null || ownColour
        ? const <LyricWord>[]
        : readingSweep(_words(shownOriginal), reading!.segments);

    final direction = (tr?.rtl ?? false) ? TextDirection.rtl : null;
    final replace = trText != null && (tr?.replace ?? false);
    final scaler = MediaQuery.textScalerOf(context);
    final own = DefaultTextStyle.of(context).style;

    /// [child] built as one text of the rolling rows: of [kind], in [style],
    /// with ruby [ruby] times its size above it, going by the marks heard in
    /// [marks] when there are some.
    Widget part(
      KRollKind kind,
      TextStyle style,
      Widget Function(StrutStyle? strut, ValueChanged<double>? reached) child, {
      double ruby = 0,
      ValueNotifier<double?>? marks,
    }) {
      if (rolled == null) return child(null, null);
      final size = scaler.scale(style.fontSize!);
      final row = kRollRowHeight(
        size,
        ratio: style.height ?? 1.3,
        ruby: size * ruby,
      );
      final roll = this.roll!;
      return KRollText(
        kind: kind,
        row: row,
        size: size,
        family: style.fontFamily,
        most: roll.most[kind],
        toTop: kind == KRollKind.words && roll.wordsToTop,
        sung: (rows) {
          final at = sweep?.position == null ? null : marks?.value;
          return at == null ? (roll.passed * rows).floor() : (at / row).floor();
        },
        child: child(
          kRollStrut(style, row, scaler),
          marks == null ? null : (at) => marks.value = at,
        ),
      );
    }

    final rubyScale = rubySpans.isEmpty
        ? 0.0
        : readingSize.lineScale * rubyUp * KRubyText.rubySizeRatio;
    Widget words() => part(
      KRollKind.words,
      own,
      (strut, reached) => _originalRow(
        shownOriginal,
        rubySpans,
        strut: strut,
        reached: reached,
      ),
      ruby: rubyScale,
      marks: rolled?.wordsAt,
    );
    Widget readingRow(TextStyle style) => part(
      KRollKind.reading,
      style,
      (strut, reached) => _smallRow(
        readingText!,
        style,
        readingWords,
        strut: strut,
        reached: reached,
      ),
      marks: rolled?.readingAt,
    );
    Widget translated(TextStyle style) => part(
      KRollKind.translation,
      style,
      (strut, _) => _added(
        trText!,
        strut == null ? style : style.copyWith(height: 1),
        direction: direction,
        strut: strut,
      ),
    );

    final children = <Widget>[
      if (replace) ...[
        part(
          KRollKind.original,
          originalStyle!,
          (strut, reached) => _smallRow(
            shownOriginal,
            originalStyle!,
            _words(shownOriginal),
            direction: originalDirection,
            align: originalAlign,
            locale: locale,
            strut: strut,
            reached: reached,
          ),
          marks: rolled?.originalAt,
        ),
        if (readingText != null) readingRow(originalStyle!),
        part(
          KRollKind.words,
          own,
          (strut, _) => _swept(
            Text(
              trText,
              textDirection: direction,
              style: strut == null && shadows == null
                  ? null
                  : TextStyle(
                      height: strut == null ? null : 1,
                      shadows: shadows,
                    ),
              strutStyle: strut,
            ),
            const [],
            const [],
            null,
            behind,
          ),
        ),
      ] else ...[
        words(),
        if (readingText != null) ...[
          const SizedBox(height: _gap),
          readingRow(readingStyle ?? originalStyle!),
        ],
        if (trText != null) ...[
          if (hug && rolled == null)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.only(top: 5),
              decoration: BoxDecoration(border: Border(top: _rule())),
              child: translated(translationStyle!),
            )
          else if (hug && roll!.rule) ...[
            // The rule of the box above, as a child of its own.
            Padding(
              padding: const EdgeInsets.only(top: 6, bottom: 5),
              child: DecoratedBox(
                decoration: BoxDecoration(border: Border(top: _rule())),
                child: const SizedBox(height: 1),
              ),
            ),
            translated(translationStyle!),
          ] else ...[
            const SizedBox(height: _gap),
            translated(translationStyle!),
          ],
        ] else if (waiting) ...[
          const SizedBox(height: _gap),
          part(
            KRollKind.translation,
            translationStyle!,
            (strut, _) => TranslationPlaceholder(
              style: translationStyle!,
              centered: textAlign == TextAlign.center,
            ),
          ),
        ],
      ],
    ];

    Widget column = rolled == null
        ? Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          )
        : KRollRows(
            limit: roll!.limit,
            moves: rolled.moves,
            onRolls: roll!.onRolls,
            children: children,
          );
    if (hug) column = IntrinsicWidth(child: column);
    if (trText != null) {
      return Semantics(
        label: '$shownOriginal, $trText',
        excludeSemantics: true,
        child: column,
      );
    }
    if (readingText != null) {
      return Semantics(
        label: shownOriginal,
        excludeSemantics: true,
        child: column,
      );
    }
    return column;
  }

  BorderSide _rule() =>
      BorderSide(color: translationStyle!.color!.withValues(alpha: .35));
}

/// [TranslatedLineText] with a [TranslatedLineText.roll]: it keeps the rows
/// the voice was last heard on.
class _Rolled extends StatefulWidget {
  const _Rolled(this.line);

  final TranslatedLineText line;

  @override
  State<_Rolled> createState() => _RolledState();
}

class _RolledState extends State<_Rolled> {
  final wordsAt = ValueNotifier<double?>(null);
  final readingAt = ValueNotifier<double?>(null);
  final originalAt = ValueNotifier<double?>(null);

  Listenable get moves => Listenable.merge([
    widget.line.roll!.position,
    wordsAt,
    readingAt,
    originalAt,
  ]);

  @override
  Widget build(BuildContext context) => widget.line._build(context, this);
}
