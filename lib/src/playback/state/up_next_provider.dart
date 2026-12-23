import 'package:flutter_riverpod/flutter_riverpod.dart';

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
