import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../lyrics/domain/lyrics_status.dart';
import '../../../../lyrics/state/playing_lyrics_providers.dart';
import '../../../../lyrics/ui/deck_ground.dart';
import '../../../../lyrics/ui/now_playing_deck_line.dart';
import '../../../../lyrics/ui/now_playing_deck_lyrics.dart';
import '../../../../lyrics/ui/now_playing_lyric_state.dart';

const deckLyricsPage = 'lyrics';

/// The lyrics of the current song.
class DeckLyricsPage extends KDeckPage {
  const DeckLyricsPage({
    required this.label,
    required this.playing,
    required this.state,
    required this.visible,
    required this.onOpen,
  });

  @override
  String get id => deckLyricsPage;

  @override
  final String label;

  final PlayingLyrics playing;
  final NowPlayingLyricState state;

  /// Whether this page is the one shown.
  final bool visible;

  @override
  final VoidCallback? onOpen;

  /// The state in words; null where there is none or the [label] says it
  /// already, as for lyrics without times.
  String? get _text =>
      state.text.isEmpty || state.text == label ? null : state.text;

  @override
  String? get spoken {
    final said = [?_text, ?state.action];
    return said.isEmpty ? null : said.join(' · ');
  }

  @override
  Widget build(BuildContext context, KDeckRoom room) {
    final page = _page(room);
    // No ground while the lyrics are looked for, or without any.
    if (playing.lyrics is! LyricsShown) return page;
    return SizedBox.fromSize(
      size: room.size,
      child: DeckGround(child: page),
    );
  }

  Widget _page(KDeckRoom room) {
    if (!room.line) {
      return DeckLyrics(
        playing: playing,
        state: state,
        size: Size(room.size.width, room.size.height - room.foot),
        visible: visible,
        foot: room.foot,
        moves: room.moves,
      );
    }
    final lyrics = playing.lyrics;
    final id = playing.trackId;
    if (lyrics is LyricsShown && lyrics.lyrics.synced && id != null) {
      // Two rows, so taller than the one line of the other pages.
      return Padding(
        padding: EdgeInsets.fromLTRB(KSpace.x6, 0, KSpace.x6, room.foot),
        child: Align(
          alignment: AlignmentDirectional.centerStart,
          child: DeckLyricLine(
            trackId: id,
            lyrics: lyrics.lyrics,
            visible: visible,
            room: room.size.height - room.foot,
          ),
        ),
      );
    }
    // In the place of a sentence the name says: the first words.
    final first = state.text == label && lyrics is LyricsShown
        ? lyrics.lyrics.lines.where((l) => !l.isGap).firstOrNull?.text
        : null;
    final text = _text ?? first;
    return KDeckLine(
      text: text ?? (state.text == label ? state.action : null),
      action: text == null ? null : state.action,
    );
  }
}
