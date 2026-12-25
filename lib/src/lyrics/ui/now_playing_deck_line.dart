import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/track_id.dart';
import '../domain/lyrics.dart';
import '../state/playing_lyrics_providers.dart';
import '../state/reading/lyrics_reading_provider.dart';
import 'lyric_sweep.dart';
import 'lyrics_gap_mark.dart';
import 'reading/reading_text_styles.dart' show readingLangLocale;
import 'sung_clock.dart';

/// The line being sung as the one line of the deck's lyrics page, in the
/// style around it. It watches the line index itself. A break, and the time
/// before the first line, show the mark of a gap.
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
    final shown = sung == null
        ? null
        : reading?.readingFor(sung)?.shownText(sung.text) ?? sung.text;
    return SungClock(
      lyrics: lyrics,
      line: sung,
      visible: visible,
      builder: (context, position) {
        if (sung == null) {
          return FittedBox(
            alignment: AlignmentDirectional.centerStart,
            fit: BoxFit.scaleDown,
            child: LyricsGapMark(
              active: false,
              color: DefaultTextStyle.of(context).style.color!,
            ),
          );
        }
        return sweptText(
          Text(
            shown!,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.fade,
            locale: locale,
          ),
          spans: position == null
              ? const []
              : lyricSweepSpans(lyricShownWords(sung.words, sung.text, shown)),
          position: position,
        );
      },
    );
  }
}
