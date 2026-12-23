import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart' hide RepeatMode;

import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/track_art.dart';
import '../../../../playback/domain/repeat_mode.dart';
import '../../../../playback/state/playback_providers.dart';
import '../../../../playback/state/playback_settings_providers.dart';
import '../../../../playback/state/track_info_providers.dart';
import '../../../../playback/ui/flight_source.dart';
import '../../../../playback/ui/track_cover.dart';
import 'cover_swiper.dart';
import 'now_playing_cover_sides.dart';

/// The page's cover: swipe to change track, and the piece that flies between
/// player surfaces.
class NowPlayingCover extends ConsumerWidget {
  const NowPlayingCover({
    super.key,
    required this.flight,
    required this.heightBudget,
    required this.onSkip,
    this.twoSided = false,
    this.onOpenLyrics,
  });
  final VoidCallback onSkip;

  /// Whether a tap turns the cover to the lyrics.
  final bool twoSided;

  /// The lyrics screen, from the lyrics side.
  final VoidCallback? onOpenLyrics;

  final FlightSource flight;
  final double heightBudget;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final place = ref.watch(
      nowPlayingProvider.select(
        (n) => (n.value?.entryId, n.value?.index, n.value?.length),
      ),
    );
    final (entryId, index, length) = place;
    // Both repeat-all modes wrap the last entry to the first, like Next.
    final repeat = ref.watch(repeatSettingProvider);
    final wraps = repeat.wrapsQueue;
    final trackId = ref.watch(
      nowPlayingProvider.select((n) => n.value?.trackId),
    );
    final loaded = trackId == null
        ? null
        : ref.watch(trackInfoProvider(trackId)).value;
    return CoverSwiper(
      entryId: entryId,
      // Previous wraps to the last entry only in plain repeat all.
      hasPrevious:
          index != null &&
          (index > 0 || (repeat == RepeatMode.all && (length ?? 0) > 1)),
      hasNext:
          index != null &&
          ((wraps && (length ?? 0) > 1) || index < (length ?? 0) - 1),
      onPrevious: () {
        onSkip();
        ref.read(playerControllerProvider).previous();
      },
      onNext: () {
        onSkip();
        ref.read(playerControllerProvider).next();
      },
      heightBudget: heightBudget,
      child: NowPlayingCoverBox(
        heightBudget: heightBudget,
        wrapCover: (cover) => FlightPieceHost(
          source: flight,
          piece: FlightPiece.cover,
          child: cover,
        ),
        builder: (context, side) {
          final art = TrackArt.ofOrNone(loaded);
          final cover = TrackCover(
            art: art,
            size: CoverSize.full,
            dimension: side,
          );
          if (!twoSided) return cover;
          return NowPlayingCoverSides(
            art: cover,
            trackArt: art,
            side: side,
            onOpenLyrics: onOpenLyrics,
          );
        },
      ),
    );
  }
}
