import 'track_id.dart';
import 'track_info.dart';

/// Whether a library song can be put in a play queue: not missing and not
/// hidden. An online (`remote`) song passes even when its plugin was removed
/// or is locked: such songs stay in the queue on purpose and the player skips
/// them with a notice. Lists read the state of the source from
/// `RemoteSources` (`TrackInfo.remote` carries the install id).
bool isPlayableTrack(TrackInfo t) =>
    t.status != TrackAvailability.missing &&
    t.status != TrackAvailability.hidden;

/// The songs a tap on a row queues: [tracks] in the order shown, each song
/// once at its first appearance, the ones that cannot play left out. Built
/// once per list and shared by its rows.
class PlayableQueue {
  PlayableQueue(Iterable<TrackInfo> tracks) {
    final ids = <TrackId>[];
    final index = <int, int>{};
    for (final t in tracks) {
      if (!isPlayableTrack(t) || index.containsKey(t.id.value)) continue;
      index[t.id.value] = ids.length;
      ids.add(t.id);
    }
    this.ids = ids;
    _index = index;
  }

  late final List<TrackId> ids;
  late final Map<int, int> _index;

  /// Place of [track] in [ids]; 0 for a song that is not in it.
  int indexOf(TrackId track) => _index[track.value] ?? 0;
}
