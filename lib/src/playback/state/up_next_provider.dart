import 'package:collection/collection.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../media/domain/track_id.dart';
import '../domain/queue_neighbours.dart';
import '../domain/repeat_mode.dart';
import 'queue_view_provider.dart';

/// What plays when the current song ends; see [upNextOf]. Notifies only when
/// that answer changes.
final upNextProvider = Provider<Neighbour>((ref) {
  final (items, current, repeat, times) = ref.watch(
    queueViewProvider.select((v) {
      final q = v.value;
      return (
        q?.items,
        q?.current,
        q?.repeat ?? RepeatMode.off,
        q?.repeatTimes ?? 0,
      );
    }),
  );
  return upNextOf(items ?? const [], current, repeat, repeatTimes: times);
});

/// The songs that play after the current one, and how many entries the queue
/// still holds after it.
class Upcoming {
  const Upcoming(this.ids, this.left);

  final List<TrackId> ids;
  final int left;

  @override
  bool operator ==(Object other) =>
      other is Upcoming &&
      other.left == left &&
      const ListEquality<TrackId>().equals(other.ids, ids);

  @override
  int get hashCode => Object.hash(left, Object.hashAll(ids));
}

/// The first [limit] songs of [upcomingOf]. Notifies only when the answer
/// changes.
final upcomingProvider = Provider.autoDispose.family<Upcoming, int>((
  ref,
  limit,
) {
  final (items, current, repeat, times) = ref.watch(
    queueViewProvider.select((v) {
      final q = v.value;
      return (
        q?.items,
        q?.current,
        q?.repeat ?? RepeatMode.off,
        q?.repeatTimes ?? 0,
      );
    }),
  );
  final list = upcomingOf(
    items ?? const [],
    current,
    repeat,
    repeatTimes: times,
    limit: limit,
  );
  return Upcoming([
    for (final item in list) item.trackId,
  ], items == null || current == null ? 0 : items.length - current - 1);
});
