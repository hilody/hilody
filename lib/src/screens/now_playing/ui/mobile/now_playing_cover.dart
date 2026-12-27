import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../../../../lyrics/state/lyrics_cover_side_provider.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/ui/flight_source.dart';
import '../../../../playback/ui/track_cover.dart';
import 'cover_swiper.dart';
import 'now_playing_cover_sides.dart';
import 'swipe_neighbours.dart';

/// The records of a record cover go early on the panel's way from the page and
/// come back late.
const double _recordFadeStart = 1 - recordFadeShare,
    _recordFadeEnd = 1 + recordFadeShare;

/// The page's cover: swipe to change track, and the piece that flies between
/// player surfaces.
class NowPlayingCover extends ConsumerWidget {
  const NowPlayingCover({
    super.key,
    required this.flight,
    required this.heightBudget,
    required this.onSkip,
    required this.swipe,
    this.twoSided = false,
    this.onOpenLyrics,
    this.disc = false,
    this.panelProgress,
  });

  /// The cover with a record behind it, turned by the [KRecordTurner] above.
  final bool disc;

  /// Panel value, by which the record goes and comes around a flight.
  final ValueListenable<double>? panelProgress;
  final VoidCallback onSkip;

  /// Owned by the page, which tells it about track changes.
  final CoverSwipe swipe;

  /// Whether a tap turns the cover to the lyrics.
  final bool twoSided;

  /// The lyrics screen, from the lyrics side.
  final VoidCallback? onOpenLyrics;

  final FlightSource flight;
  final double heightBudget;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final entryId = ref.watch(
      nowPlayingProvider.select((n) => n.value?.entryId),
    );
    final trackId = ref.watch(
      nowPlayingProvider.select((n) => n.value?.trackId),
    );
    final loaded = trackId == null
        ? null
        : ref.watch(trackInfoProvider(trackId)).value;
    final radius = NowPlayingBleed.maybeOf(context) == null
        ? null
        : BorderRadius.zero;
    // Read now: a skip can be sent after this element is gone.
    final player = ref.read(playerControllerProvider);
    final lyricsUp = twoSided && ref.watch(lyricsCoverSideProvider);
    // The lyrics side of the disc, cut as the square cover is.
    final lyricsClip = disc ? KRadius.lg : null;
    Widget covers({double? step}) {
      Widget discBox(TrackArt art, double side, {bool flies = false}) {
        // The label and the album cover are one picture at one size, so one
        // decode.
        final picture = TrackCover(
          art: art,
          size: CoverSize.full,
          dimension: KDiscCover.albumSide(side),
          radius: BorderRadius.zero,
          thumbWhileLoading: true,
        );
        return KDiscCover(
          side: side,
          label: picture,
          album: picture,
          wrapRecord: !flies
              ? null
              : (record) => KPanelFade(
                  progress: panelProgress,
                  fadeInStart: _recordFadeStart,
                  fadeOutEnd: _recordFadeEnd,
                  child: record,
                ),
          wrapAlbum: !flies
              ? null
              : (cover) => FlightPieceHost(
                  source: flight,
                  piece: FlightPiece.cover,
                  child: cover,
                ),
        );
      }

      Widget? neighbour(SwipeNeighbour? song) => song == null
          ? null
          : NowPlayingCoverBox(
              heightBudget: heightBudget,
              plain: disc,
              builder: (context, side) {
                final art = TrackArt.ofOrNone(song.info);
                // As the song that stands will look once it is here.
                if (lyricsUp) {
                  final ground = CoverLyricsGround(art: art, side: side);
                  return lyricsClip == null
                      ? ground
                      : ClipRRect(borderRadius: lyricsClip, child: ground);
                }
                if (disc) return discBox(art, side);
                return TrackCover(
                  art: art,
                  size: CoverSize.full,
                  dimension: side,
                  radius: radius,
                );
              },
            );
      return SwipeNeighbours(
        swipe: swipe,
        builder: (context, previous, next) => CoverSwiper(
          swipe: swipe,
          step: step,
          entryId: entryId,
          hasPrevious: previous != null,
          hasNext: next != null,
          previousCover: neighbour(previous),
          nextCover: neighbour(next),
          onPrevious: () {
            onSkip();
            player.previous();
          },
          onNext: () {
            onSkip();
            player.next();
          },
          heightBudget: heightBudget,
          child: NowPlayingCoverBox(
            heightBudget: heightBudget,
            plain: disc,
            // The disc's album cover flies, not its box.
            wrapCover: disc
                ? null
                : (cover) => FlightPieceHost(
                    source: flight,
                    piece: FlightPiece.cover,
                    child: cover,
                  ),
            builder: (context, side) {
              final art = TrackArt.ofOrNone(loaded);
              final cover = disc
                  ? discBox(art, side, flies: true)
                  : TrackCover(
                      art: art,
                      size: CoverSize.full,
                      dimension: side,
                      radius: radius,
                      thumbWhileLoading: true,
                    );
              if (!twoSided) return cover;
              return NowPlayingCoverSides(
                art: cover,
                trackArt: art,
                side: side,
                lyricsClip: lyricsClip,
                onOpenLyrics: onOpenLyrics,
              );
            },
          ),
        ),
      );
    }

    if (!disc) return covers();
    // The records stand a step apart that follows the page's width.
    return KDiscSteps(
      heightBudget: heightBudget,
      builder: (context, step) => covers(step: step),
    );
  }
}
