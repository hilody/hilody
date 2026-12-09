import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'home_refresh.dart';
import 'home_store_provider.dart';

/// Oldest and newest `added_at` of the library songs (the first and last day
/// the custom range of Mới thêm can pick); null with no library song.
final homeAddedBoundsProvider =
    FutureProvider.autoDispose<({int first, int last})?>((ref) {
      ref.watch(homeRefreshProvider);
      final store = ref.read(homeStoreProvider);
      return trackedHomeRead(ref, 'added bounds', store.addedBounds);
    }, retry: (_, _) => null);

/// Local days of the epoch-ms window `[start, end)` on which a library song
/// was added (the dots of the calendar): one probe per day.
final homeAddedDaysProvider = FutureProvider.autoDispose
    .family<Set<DateTime>, ({int start, int end})>((ref, window) {
      ref.watch(homeRefreshProvider);
      final store = ref.read(homeStoreProvider);
      return trackedHomeRead(
        ref,
        'added days',
        () => store.addedDays(window.start, window.end),
      );
    }, retry: (_, _) => null);
