import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../text/domain/line_reading.dart';
import '../../domain/reading/reading_prefs.dart';
import '../reading/reading_text_styles.dart';
import 'line_translation.dart';
import 'translation_placeholder.dart';

/// Space between stacked rows within a single lyric line.
const double _gap = 2;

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
    required this.textAlign,
    required this.duration,
    this.curve = KMotion.emphasized,
    this.hug = false,
    this.rubyUp = 1,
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

  Widget _added(
    String text,
    TextStyle style, {
    TextDirection? direction,
    Locale? locale,
  }) => AnimatedDefaultTextStyle(
    style: locale == null ? style : style.copyWith(locale: locale),
    duration: duration,
    curve: curve,
    textAlign: textAlign,
    child: Text(text, textDirection: direction, locale: locale),
  );

  Widget _originalRow(String shown, List<KRubySpan> rubySpans) {
    if (rubySpans.isEmpty) {
      return Text(
        shown,
        style: locale == null ? null : TextStyle(locale: locale),
        locale: locale,
      );
    }
    return KRubyText(
      shown,
      spans: rubySpans,
      readingScale: readingSize.lineScale * rubyUp,
      rubyColor: rubyColor,
      locale: locale,
      textAlign: textAlign,
    );
  }

  @override
  Widget build(BuildContext context) {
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

    if (trText == null && !waiting && readingText == null) {
      return _originalRow(shownOriginal, rubySpans);
    }

    final direction = (tr?.rtl ?? false) ? TextDirection.rtl : null;
    final replace = trText != null && (tr?.replace ?? false);
    final children = <Widget>[
      if (replace) ...[
        _added(shownOriginal, originalStyle!, locale: locale),
        if (readingText != null) _added(readingText, originalStyle!),
        Text(trText, textDirection: direction),
      ] else ...[
        _originalRow(shownOriginal, rubySpans),
        if (readingText != null) ...[
          const SizedBox(height: _gap),
          _added(readingText, readingStyle ?? originalStyle!),
        ],
        if (trText != null) ...[
          if (hug)
            Container(
              margin: const EdgeInsets.only(top: 6),
              padding: const EdgeInsets.only(top: 5),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: translationStyle!.color!.withValues(alpha: .35),
                  ),
                ),
              ),
              child: _added(trText, translationStyle!, direction: direction),
            )
          else ...[
            const SizedBox(height: _gap),
            _added(trText, translationStyle!, direction: direction),
          ],
        ] else if (waiting) ...[
          const SizedBox(height: _gap),
          TranslationPlaceholder(
            style: translationStyle!,
            centered: textAlign == TextAlign.center,
          ),
        ],
      ],
    ];

    Widget column = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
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
}
