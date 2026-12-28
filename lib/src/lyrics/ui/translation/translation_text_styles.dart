import 'package:material_ui/material_ui.dart';

import '../lyrics_text_styles.dart';
import '../../domain/lyrics_display_prefs.dart';
import '../../domain/translation/translation_size.dart';

/// Share of `onSurface` the sung line's translation has.
const double _currentAlpha = 0.64;

TextStyle _scaled(TextStyle line, double scale, Color color) => line.copyWith(
  fontSize: (line.fontSize ?? 16) * scale,
  fontWeight: FontWeight.w500,
  color: color,
);

Color _syncedColor(BuildContext context, bool current, LyricsDim dim) {
  final onSurface = Theme.of(context).colorScheme.onSurface;
  final floor = Theme.of(context).extension<LyricsDimFloor>();
  if (floor?.colour case final colour?) return colour;
  final fixed = floor?.added;
  if (fixed != null) return onSurface.withValues(alpha: fixed);
  // Other lines are as dim as the lyrics are, but never dimmer than the sung
  // line's translation (the "no dimming" level would make them brighter).
  final alpha = current
      ? _currentAlpha
      : lyricsDimAlpha(context, dim) < _currentAlpha
      ? lyricsDimAlpha(context, dim)
      : _currentAlpha;
  return onSurface.withValues(alpha: alpha);
}

/// The translation under (or the main text of a replaced) synced [line].
TextStyle lyricsTranslationStyle(
  BuildContext context, {
  required TextStyle line,
  required bool current,
  required LyricsDim dim,
  required TranslationSize size,
}) => _scaled(line, size.translation, _syncedColor(context, current, dim));

/// The small dim original above the translation of a replaced synced line.
TextStyle lyricsReplacedOriginalStyle(
  BuildContext context, {
  required TextStyle line,
  required bool current,
  required LyricsDim dim,
  required TranslationSize size,
}) => _scaled(line, size.replacedOriginal, _syncedColor(context, current, dim));

/// The translation under a plain-lyrics line.
TextStyle plainTranslationStyle(
  BuildContext context,
  TextStyle plain,
  TranslationSize size,
) => _scaled(
  plain,
  size.plainTranslation,
  Theme.of(context).colorScheme.onSurfaceVariant,
).copyWith(fontWeight: plain.fontWeight);

/// The small original above the translation of a replaced plain line.
TextStyle plainReplacedOriginalStyle(
  BuildContext context,
  TextStyle plain,
  TranslationSize size,
) => _scaled(
  plain,
  size.plainReplacedOriginal,
  Theme.of(context).colorScheme.onSurfaceVariant,
).copyWith(fontWeight: plain.fontWeight);
