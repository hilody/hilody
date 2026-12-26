import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../lyrics/domain/lyrics_status.dart';
import '../../../../lyrics/state/playing_lyrics_providers.dart';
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

  String? get _text => state.text.isEmpty ? null : state.text;

  @override
  String? get spoken => _text == null || state.action == null
      ? _text
      : '$_text · ${state.action}';

  @override
  Widget build(BuildContext context, KDeckRoom room) {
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
          ),
        ),
      );
    }
    return KDeckLine(text: _text, action: _text == null ? null : state.action);
  }
}
