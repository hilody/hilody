import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../text/domain/romanizer.dart';
import '../../../text/domain/ruby_span.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../../domain/reading/lyrics_reading.dart';
import '../../domain/reading/reading_prefs.dart';

/// Share of `onSurface` used for the active line's reading line and ruby.
const double _currentAlpha = 0.64;

/// Converts domain [RubySpan]s to design-system [KRubySpan]s for [KRubyText].
List<KRubySpan> toKRubySpans(List<RubySpan> spans) => [
  for (final span in spans)
    KRubySpan(start: span.start, end: span.end, text: span.text),
];

/// Script-appropriate [Locale] for CJK/Hangul lyric rendering (`ja`, `zh`,
/// `ko`), or `null` when the lyrics are not CJK/Hangul.
Locale? readingLangLocale(ReadingLang? lang) => switch (lang) {
  ReadingLang.ja => const Locale('ja'),
  ReadingLang.zh => const Locale('zh'),
  ReadingLang.ko => const Locale('ko'),
  null => null,
};

/// Color of a synced line's reading line or ruby annotation: matches the
/// translation layer (`onSurface` at 64 % when current, dimmed otherwise).
Color lyricsReadingColor(
  BuildContext context, {
  required bool current,
  required LyricsDim dim,
}) {
  final onSurface = Theme.of(context).colorScheme.onSurface;
  final alpha = current
      ? _currentAlpha
      : dim.alpha < _currentAlpha
      ? dim.alpha
      : _currentAlpha;
  return onSurface.withValues(alpha: alpha);
}

/// Style of the romanized / pinyin reading line under a synced lyric line.
TextStyle lyricsReadingLineStyle(
  BuildContext context, {
  required TextStyle line,
  required bool current,
  required LyricsDim dim,
  required ReadingSize size,
}) {
  final baseSize =
      line.fontSize ?? Theme.of(context).textTheme.bodyLarge!.fontSize!;
  return line.copyWith(
    fontSize: baseSize * size.lineScale,
    fontWeight: FontWeight.w500,
    letterSpacing: 0.2,
    color: lyricsReadingColor(context, current: current, dim: dim),
  );
}

/// Style of the reading line under a plain-lyrics or full-lyrics line.
TextStyle plainReadingLineStyle(
  BuildContext context,
  TextStyle plain,
  ReadingSize size,
) {
  final baseSize =
      plain.fontSize ?? Theme.of(context).textTheme.bodyMedium!.fontSize!;
  final scale = 0.75 * (size.lineScale / ReadingSize.medium.lineScale);
  return plain.copyWith(
    fontSize: baseSize * scale,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
  );
}

/// Style of the reading line under the active row of the Now Playing card.
TextStyle cardReadingLineStyle(
  BuildContext context,
  TextStyle line,
  ReadingSize size,
) {
  final baseSize =
      line.fontSize ?? Theme.of(context).textTheme.bodyLarge!.fontSize!;
  return line.copyWith(
    fontSize: baseSize * size.lineScale,
    fontWeight: FontWeight.w500,
    color: Theme.of(context).colorScheme.onSurface
        .withValues(alpha: _currentAlpha),
  );
}

/// Localized end-of-lyrics credit label for [source], or `null` when the
/// reading came purely from inline bracket annotations (T10) with no engine or
/// plugin to credit.
String? readingCreditText(AppLocalizations l10n, ReadingSource source) =>
    switch (source) {
      InlineReadingSource() => null,
      EngineReadingSource() => l10n.lyricsReadingCreditOnDevice,
      PluginReadingSource(:final pluginName, :final installId) =>
        l10n.lyricsReadingCreditBy(pluginName ?? installId),
      CombinedReadingSource(:final plugin) => l10n.lyricsReadingCreditCombined(
        plugin.pluginName ?? plugin.installId,
      ),
    };
