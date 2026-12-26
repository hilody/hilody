import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/track_id.dart';
import '../../text/domain/line_reading.dart';
import '../domain/lyrics.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/reading/lyrics_reading_provider.dart';
import 'deck_roll_clock.dart';
import 'deck_translation.dart';
import 'lyric_sweep.dart';
import 'lyrics_gap_mark.dart';
import 'reading/reading_text_styles.dart' show readingLangLocale;
import 'translation/line_translation.dart';
import 'translation/translated_line_text.dart';

/// The line being sung on a low deck: one row of it, and under it one of its
/// translation, or of its reading without one; large text has the words only.
/// A longer text rolls its row. It watches the line index itself. A break, and
/// the time before the first line, show the mark of a gap.
class DeckLyricLine extends ConsumerWidget {
  const DeckLyricLine({
    super.key,
    required this.trackId,
    required this.lyrics,
    required this.visible,
  });

  final TrackId trackId;
  final Lyrics lyrics;

  /// Whether this page of the deck is the one shown.
  final bool visible;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final index = ref.watch(playingLyricsLineProvider);
    final reading = ref
        .watch(lyricsReadingProvider((trackId: trackId, lyrics: lyrics)))
        .asData
        ?.value;
    final locale = readingLangLocale(
      ref.watch(lyricsDetectedLangProvider((trackId: trackId, lyrics: lyrics))),
    );
    final lines = lyrics.lines;
    final line = index < 0 || index >= lines.length ? null : lines[index];
    final sung = line == null || line.isGap ? null : line;
    final of = sung == null ? null : reading?.readingFor(sung);
    // No ruby: a row this low has no place above the words.
    final bare = of == null
        ? null
        : LineReading(
            displayText: of.displayText,
            text: of.text,
            segments: of.segments,
          );
    final shown = sung == null ? null : bare?.shownText(sung.text) ?? sung.text;
    final words = sung == null
        ? const <LyricWord>[]
        : lyricShownWords(sung.words, sung.text, shown!);

    final theme = Theme.of(context);
    final scaler = MediaQuery.textScalerOf(context);
    final onSurface = theme.colorScheme.onSurface;
    final big = scaler.scale(10) >= 16;
    final main = theme.textTheme.bodyLarge!.copyWith(
      fontSize: 16,
      height: 23 / 16,
      fontWeight: FontWeight.w600,
      letterSpacing: 0,
    );
    final added = main.copyWith(
      fontSize: 13,
      height: 18 / 13,
      color: onSurface.withValues(alpha: .82),
    );
    final row = kRollRowHeight(scaler.scale(16), ratio: main.height!);
    final under = kRollRowHeight(scaler.scale(13), ratio: added.height!);
    final still = MediaQuery.disableAnimationsOf(context);

    return DeckTranslation(
      trackId: trackId,
      visible: visible,
      builder: (context, layout, view) {
        final translated = sung == null || layout == null || view == null
            ? (text: null, pending: false)
            : lineTranslationOf(sung, view);
        return DeckRollClock(
          lyrics: lyrics,
          index: sung == null ? -1 : index,
          words: words,
          visible: visible,
          builder: (context, position, range, onRolls) {
            if (sung == null) {
              return FittedBox(
                alignment: AlignmentDirectional.centerStart,
                fit: BoxFit.scaleDown,
                child: LyricsGapMark(active: false, color: onSurface),
              );
            }
            return KGroundAccent(
              key: ValueKey(index),
              unsung: lyricUnsungOnCover,
              builder: (context, accent) => DefaultTextStyle.merge(
                style: main.copyWith(color: accent),
                child: TranslatedLineText(
                  original: sung.text,
                  reading: bare,
                  translation: LineTranslation(
                    text: translated.text,
                    pending: visible && translated.pending,
                    replace: layout?.replace ?? false,
                    rtl: layout?.rtl ?? false,
                  ),
                  translationStyle: added,
                  originalStyle: added,
                  readingStyle: added,
                  locale: locale,
                  originalDirection: lyricDirectionOf(shown!),
                  textAlign: TextAlign.start,
                  duration: Duration.zero,
                  sweep: words.isEmpty
                      ? null
                      : (
                          words: sung.words,
                          position: still ? null : position,
                          unsung: lyricUnsungOnCover,
                          sung: onSurface,
                        ),
                  roll: LineRoll(
                    // Large text has room for the words alone; else a second
                    // row too, 2 under the first.
                    limit: big ? row : row + 2 + under,
                    position: position,
                    range: range!,
                    most: const {KRollKind.words: 1},
                    onRolls: onRolls,
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}
