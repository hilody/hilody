import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../media/domain/track_id.dart';
import '../domain/play_failure.dart';
import 'playback_providers.dart';
import 'player_ready.dart';

/// Gated like [hasCurrentTrackProvider]: listening earlier would create the
/// player while a widget builds.
final _failureStreamProvider = StreamProvider<Map<TrackId, PlayFailure>>(
  (ref) => ref.watch(playerCreatedProvider)
      ? ref.watch(playerControllerProvider).failures
      : const Stream.empty(),
);

/// Why songs could not play, by track.
final playFailuresProvider = Provider<Map<TrackId, PlayFailure>>(
  (ref) => ref.watch(_failureStreamProvider).value ?? const {},
);

/// The reason of one song, so a change rebuilds only its row.
final trackFailureProvider = Provider.family<PlayFailure?, TrackId>(
  (ref, id) => ref.watch(playFailuresProvider.select((m) => m[id])),
  isAutoDispose: true,
);

/// Why the current song stopped; null while it plays (it is being retried).
final currentFailureProvider = Provider<PlayFailure?>((ref) {
  if (!ref.watch(hasCurrentTrackProvider)) return null;
  final (id, playing) = ref.watch(
    nowPlayingProvider.select(
      (n) => (n.value?.trackId, n.value?.playing ?? false),
    ),
  );
  return id == null || playing ? null : ref.watch(trackFailureProvider(id));
});
