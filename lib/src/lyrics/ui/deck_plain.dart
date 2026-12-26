import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/track_id.dart';
import '../domain/lyrics.dart';
import '../state/reading/lyrics_reading_provider.dart';
import 'deck_translation.dart';
import 'lyric_sweep.dart';
import 'reading/reading_text_styles.dart' show readingLangLocale;
import 'style/code_font.dart' show lyricsFaceWeight;
import 'translation/line_translation.dart';

/// The first lines of lyrics without times, standing still on the deck.
class DeckPlain extends ConsumerWidget {
  const DeckPlain({
    super.key,
    required this.trackId,
    required this.lyrics,
    required this.room,
    required this.foot,
    required this.moves,
    required this.visible,
    required this.big,
  });

  final TrackId trackId;
  final Lyrics lyrics;
  final double room;
  final double foot;
  final Listenable? moves;
  final bool visible;

  /// Large text: two lines, no translation.
  final bool big;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reading = ref
        .watch(lyricsReadingProvider((trackId: trackId, lyrics: lyrics)))
        .asData
        ?.value;
    final locale = readingLangLocale(
      ref.watch(lyricsDetectedLangProvider((trackId: trackId, lyrics: lyrics))),
    );
    final scaler = MediaQuery.textScalerOf(context);
    final theme = Theme.of(context);
    final onSurface = theme.colorScheme.onSurface;
    final size = big ? 16.0 : 19.0;
    var row = scaler.scale(size) * (big ? 20 / 16 : 28 / 19);
    // Two large lines have to fit.
    if (big) row = math.min(row, (room / 2).floorToDouble());
    row = (row - 1e-6).ceilToDouble();
    final line = lyricsFaceWeight(
      theme.textTheme.bodyLarge!.copyWith(
        fontSize: size,
        height: 1,
        fontWeight: FontWeight.w600,
        letterSpacing: 0,
        color: onSurface,
      ),
    );
    final under = line.copyWith(
      fontSize: 14,
      color: onSurface.withValues(alpha: .82),
    );
    final underRow = (scaler.scale(20) - 1e-6).ceilToDouble();

    Widget text(
      String text,
      TextStyle style,
      double height, {
      TextDirection? direction,
      Locale? locale,
    }) => SizedBox(
      height: height,
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        textDirection: direction ?? lyricDirectionOf(text),
        locale: locale,
        style: style,
        strutStyle: kRollStrut(style, height, scaler),
      ),
    );

    final lines = [...lyrics.lines.where((l) => !l.isGap).take(big ? 2 : 5)];
    return DeckTranslation(
      trackId: trackId,
      visible: visible,
      builder: (context, layout, view) {
        Widget entry(LyricLine at) {
          final shown = reading?.readingFor(at)?.shownText(at.text) ?? at.text;
          final of = big || layout == null || view == null
              ? null
              : lineTranslationOf(at, view).text;
          final replace = of != null && layout!.replace;
          final rtl = layout != null && layout.rtl ? TextDirection.rtl : null;
          return Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (replace)
                text(of, line, row, direction: rtl)
              else ...[
                text(shown, line, row, locale: locale),
                if (of != null) text(of, under, underRow, direction: rtl),
              ],
            ],
          );
        }

        if (lines.isEmpty) return const SizedBox.shrink();
        return KSungStack(
          limit: room,
          reach: room + foot,
          gap: 0,
          sung: entry(lines.first),
          after: [for (final l in lines.skip(1)) entry(l)],
          fade: KGroundFade(moves: moves),
        );
      },
    );
  }
}
