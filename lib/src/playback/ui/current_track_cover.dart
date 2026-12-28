import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../media/domain/cover_files.dart';
import '../../media/domain/track_art.dart';
import '../state/playback_providers.dart';
import '../state/track_info_providers.dart';
import 'flight_source.dart';
import 'track_cover.dart';

/// The cover of the current song. Whatever its [dimension], the picture is
/// decoded for a card, so one form can take over from the other without
/// loading it again.
class CurrentTrackCover extends ConsumerWidget {
  const CurrentTrackCover({
    super.key,
    required this.dimension,
    this.radius,
    this.circle = false,
  });

  final double dimension;
  final BorderRadius? radius;
  final bool circle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = ref.watch(nowPlayingProvider.select((n) => n.value?.trackId));
    final info = id == null ? null : ref.watch(trackInfoProvider(id)).value;
    return TrackCover(
      art: TrackArt.ofOrNone(info),
      size: CoverSize.thumb,
      dimension: dimension,
      decodeSize: KMediaCard.coverSize,
      radius: radius,
      circle: circle,
    );
  }
}

/// The current cover flying between two places, its corners going from
/// [fromRadius] to [toRadius] and its turn from [fromTurn] to [toTurn]
/// (radians; upright without one). Of two turned ends the pill is the first.
KFlightLayer currentCoverFlight({
  required Rect? Function() from,
  required Rect? Function() to,
  required BorderRadius fromRadius,
  required BorderRadius toRadius,
  double Function()? fromTurn,
  double Function()? toTurn,
}) => KFlightLayer(
  from: from,
  to: to,
  builder: (context, rect, t) => Transform.rotate(
    angle: coverTurnBetween(
      fromTurn,
      toTurn,
      pillTurnShare(t, pillFirst: fromTurn != null),
    ),
    child: ClipRRect(
      borderRadius: BorderRadius.lerp(fromRadius, toRadius, t)!,
      child: const FittedBox(
        fit: BoxFit.fill,
        child: CurrentTrackCover(
          dimension: KMediaCard.coverSize,
          radius: BorderRadius.zero,
        ),
      ),
    ),
  ),
);
