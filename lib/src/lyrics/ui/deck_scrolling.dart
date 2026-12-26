import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/track_art.dart';
import '../../media/domain/track_id.dart';
import '../../playback/state/track_info_providers.dart';
import '../../plugins/domain/package/lyrics_spec.dart';
import '../domain/lyrics.dart';
import '../domain/lyrics_display_prefs.dart';
import '../domain/lyrics_style.dart';
import '../state/playing_lyrics_providers.dart';
import 'deck_translation.dart';
import 'style/lyrics_style_look.dart';
import 'style/scene_layer.dart' show lyricsSceneRoom;
import 'synced_lyrics_view.dart';

/// The room the view on the deck leaves at its sides.
const double _side = 24;

/// What a fading view keeps of its words clear of the fade, and one that does
/// not fade of the foot.
const double _fadeRoom = 14;
const double _footRoom = 6;

/// The synced lyrics of a style that scrolls on the deck: its own view, low,
/// running on to the edge of the screen. It is built only while its page is
/// shown or coming in.
class DeckScrolling extends ConsumerWidget {
  const DeckScrolling({
    super.key,
    required this.trackId,
    required this.lyrics,
    required this.style,
    required this.skin,
    required this.size,
    required this.foot,
    required this.moves,
    required this.visible,
    required this.low,
  });

  final TrackId trackId;
  final Lyrics lyrics;
  final LyricsStyle style;
  final LyricsSpec? skin;

  /// The page above the foot.
  final Size size;
  final double foot;
  final Listenable? moves;
  final bool visible;
  final bool low;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entryId = ref.watch(playingLyricsProvider.select((p) => p.entryId));
    final look = lyricsStyleLook(style, const [], skin: skin);
    final art = look.showsCover
        ? TrackArt.ofOrNone(ref.watch(trackInfoProvider(trackId)).value)
        : TrackArt.none;
    final shown = KBottomDeck.pageShownOf(context);
    final height = size.height + foot;
    final floor = size.height - (look.deckFades ? _fadeRoom : _footRoom);
    return SizedBox(
      height: height,
      width: size.width,
      child: DeckTranslation(
        trackId: trackId,
        visible: visible,
        builder: (context, layout, translation) {
          if (!shown) return const SizedBox.shrink();
          return Stack(
            children: [
              SyncedLyricsView(
                key: ValueKey((entryId, lyrics, style, skin)),
                deck: (
                  top: look.deckTop(low),
                  floor: floor,
                  low: low,
                  translates: translation != null,
                ),
                style: style,
                skin: skin,
                lyrics: lyrics,
                lineSize: look.deckLineSize,
                sidePadding: _side,
                viewportHeight: height,
                dim: LyricsDim.light,
                align: LyricsAlign.style,
                autoReturn: LyricsAutoReturn.off,
                art: art,
                bubbleMax: ({required big}) => size.width - 2 * _side - 52,
                column: size.width,
                trackId: trackId,
                dictPrompt: false,
              ),
              if (look.deckFades)
                Positioned(
                  left: 0,
                  // The pictures of a scene run on to the edge.
                  right: skin?.scene == null ? 0 : lyricsSceneRoom,
                  top: floor,
                  bottom: 0,
                  child: KGroundFade(moves: moves),
                ),
            ],
          );
        },
      ),
    );
  }
}
