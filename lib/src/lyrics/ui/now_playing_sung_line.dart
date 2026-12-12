import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart' show Bidi;
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/track_id.dart';
import '../domain/lyrics.dart';
import '../domain/translation/translation_size.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/translation/translation_layout_provider.dart';
import '../state/translation/translation_providers.dart';
import 'lyrics_gap_mark.dart';
import 'translation/line_translation.dart';
import 'translation/shown_translation.dart';
import 'translation/translation_placeholder.dart';

/// One row of the lyric line under the cover: its text size and line height
/// at 100 % text. The lyrics text size and alignment settings do not apply.
class SungLineRow {
  const SungLineRow._(this.fontSize, this.lineHeight, this.letterSpacing);

  SungLineRow.translation(TranslationSize size) : this._(size.card, 20, 0.25);

  /// The sung line, or the translation that replaces it.
  static const line = SungLineRow._(18, 24, 0);

  /// The original above a replacing translation.
  static const small = SungLineRow._(12, 16, 0.4);

  final double fontSize;
  final double lineHeight;
  final double letterSpacing;

  double heightIn(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(fontSize) * lineHeight / fontSize;

  TextStyle styleOf(BuildContext context, Color color) =>
      Theme.of(context).textTheme.bodyLarge!.copyWith(
        fontSize: fontSize,
        height: lineHeight / fontSize,
        fontWeight: this == line ? FontWeight.w700 : FontWeight.w400,
        letterSpacing: letterSpacing,
        color: color,
      );

  /// [text] centred in this row, "…" when it is longer. The strut keeps the
  /// row height for a script the app font does not have.
  Widget text(
    BuildContext context,
    String text, {
    required Color color,
    int maxLines = 1,
    TextDirection? direction,
  }) {
    final style = styleOf(context, color);
    return Text(
      text,
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: TextAlign.center,
      textDirection: direction ?? _directionOf(text),
      style: style,
      strutStyle: StrutStyle.fromTextStyle(style, forceStrutHeight: true),
    );
  }
}

/// The direction of the first letter that has one; null leaves the page's.
TextDirection? _directionOf(String text) => Bidi.startsWithRtl(text)
    ? TextDirection.rtl
    : Bidi.startsWithLtr(text)
    ? TextDirection.ltr
    : null;

/// The line of synced [lyrics] being sung, with its translation. It watches
/// the line index itself, so a new line rebuilds nothing above it. Empty
/// before the first line.
class SungLine extends ConsumerWidget {
  const SungLine({
    super.key,
    required this.trackId,
    required this.lyrics,
    required this.translationSize,
  });

  final TrackId trackId;
  final Lyrics lyrics;
  final TranslationSize translationSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(playingLyricsLineProvider);
    final layout = ref.watch(translationLayoutProvider(trackId));
    final lines = lyrics.lines;
    final line = index < 0 || index >= lines.length ? null : lines[index];
    return TranslationPresence(
      trackId: trackId,
      active: layout != null,
      child: line == null
          ? const SizedBox.shrink()
          : _FadeIn(
              key: ValueKey((trackId, index)),
              child: KGroundAccent(
                builder: (context, accent) => line.isGap
                    ? Center(child: LyricsGapMark(active: true, color: accent))
                    : _SungRows(
                        trackId: trackId,
                        line: line,
                        layout: layout,
                        accent: accent,
                        translationSize: translationSize,
                      ),
              ),
            ),
    );
  }
}

/// The rows of one sung line: the line (two rows when it is alone), or the
/// line and its translation, or the small original above a replacing one.
class _SungRows extends ConsumerWidget {
  const _SungRows({
    required this.trackId,
    required this.line,
    required this.layout,
    required this.accent,
    required this.translationSize,
  });

  final TrackId trackId;
  final LyricLine line;

  /// Null while translation is off: then none is asked for.
  final TranslationLayout? layout;
  final Color accent;
  final TranslationSize translationSize;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final layout = this.layout;
    final shown = layout == null
        ? (text: null, pending: false)
        : ref.watch(
            trackTranslationProvider(trackId)
                .select((v) => lineTranslationOf(line, v)),
          );
    final quiet = Theme.of(context).colorScheme.onSurfaceVariant;
    final translated = shown.text;
    final rtl = layout != null && layout.rtl ? TextDirection.rtl : null;
    const main = SungLineRow.line;
    final extra = SungLineRow.translation(translationSize);
    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: translated != null && layout!.replace
          ? [
              SungLineRow.small.text(context, line.text, color: quiet),
              main.text(context, translated, color: accent, direction: rtl),
            ]
          : [
              main.text(
                context,
                line.text,
                color: accent,
                maxLines: translated == null && !shown.pending ? 2 : 1,
              ),
              if (translated != null)
                extra.text(context, translated, color: quiet, direction: rtl)
              else if (shown.pending)
                SizedBox(
                  height: extra.heightIn(context),
                  child: Center(
                    child: TranslationPlaceholder(
                      style: extra.styleOf(context, quiet),
                      centered: true,
                    ),
                  ),
                ),
            ],
    );
  }
}

/// Fades [child] in once, when it is first built; at once with animations off.
class _FadeIn extends StatelessWidget {
  const _FadeIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: KMotion.lineFade,
      builder: (context, opacity, child) =>
          Opacity(opacity: opacity, child: child),
      child: child,
    );
  }
}
