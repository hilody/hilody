import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../media/domain/track_info.dart';
import '../../domain/browse/browse_items.dart';
import '../../domain/home/home_limits.dart';
import '../../domain/home/home_windows.dart';
import 'home_refresh.dart';
import 'home_store_provider.dart';

final _log = Logger('library.home');

/// What the "Mới thêm" chips hold for the session: the choice the user made
/// (null = none yet, the default applies) and the last custom range, which
/// stays picked in the dialog after a preset replaced it.
class HomeAddedSelection {
  const HomeAddedSelection({this.picked, this.lastRange});

  final HomeAddedChoice? picked;
  final HomeAddedRange? lastRange;
}

/// Session only, never auto-disposed: leaving Home and coming back keeps it.
/// Shared by the shelf and its see-all page.
final addedWindowChoiceProvider =
    NotifierProvider<HomeAddedChoiceNotifier, HomeAddedSelection>(
      HomeAddedChoiceNotifier.new,
    );

class HomeAddedChoiceNotifier extends Notifier<HomeAddedSelection> {
  @override
  HomeAddedSelection build() => const HomeAddedSelection();

  void choose(HomeAddedChoice choice) {
    state = HomeAddedSelection(
      picked: choice,
      lastRange: choice is HomeAddedRange ? choice : state.lastRange,
    );
  }
}

/// Runs [read] as a tracked Home read. A failure is logged by type only (no
/// SQL, no titles) and rethrown: the provider keeps its previous rows and
/// nothing retries.
Future<T> _tracked<T>(Ref ref, String shelf, Future<T> Function() read) async {
  try {
    return await ref.read(homeRefreshProvider.notifier).track(read());
  } on Object catch (e) {
    _log.warning('Reading the $shelf shelf failed: ${e.runtimeType}');
    rethrow;
  }
}

/// Whether the library holds any song (the page's empty state).
final homeHasTracksProvider = FutureProvider.autoDispose<bool>((ref) {
  ref.watch(homeRefreshProvider);
  final store = ref.read(homeStoreProvider);
  return _tracked(ref, 'library', store.hasTracks);
}, retry: (_, _) => null);

/// The choice in force: the user's, else the smallest preset that holds the
/// newest song added (all when none, or older than 30 days).
final effectiveAddedChoiceProvider =
    FutureProvider.autoDispose<HomeAddedChoice>((ref) async {
      final picked = ref.watch(
        addedWindowChoiceProvider.select((s) => s.picked),
      );
      if (picked != null) return picked;
      ref.watch(homeRefreshProvider);
      final store = ref.read(homeStoreProvider);
      final now = ref.read(homeClockProvider)();
      final newest = await _tracked(ref, 'added', store.newestAddedAt);
      return HomeAddedPreset(defaultAddedWindow(newest, now));
    }, retry: (_, _) => null);

/// Songs played last.
final homeRecentProvider = FutureProvider.autoDispose<List<TrackInfo>>((ref) {
  ref.watch(homeRefreshProvider);
  final store = ref.read(homeStoreProvider);
  return _tracked(ref, 'recent', () async {
    final ids = await store.recentTrackIds(homeShelfLimit);
    return store.trackInfos(ids);
  });
}, retry: (_, _) => null);

/// Library songs added in the chosen range.
final homeAddedProvider = FutureProvider.autoDispose<List<TrackInfo>>((
  ref,
) async {
  final choice = await ref.watch(effectiveAddedChoiceProvider.future);
  ref.watch(homeRefreshProvider);
  final store = ref.read(homeStoreProvider);
  final bounds = addedChoiceBounds(choice, ref.read(homeClockProvider)());
  return _tracked(ref, 'added', () async {
    final ids = await store.addedTrackIds(
      since: bounds.since,
      until: bounds.until,
      limit: homeShelfLimit,
    );
    return store.trackInfos(ids);
  });
}, retry: (_, _) => null);

/// Songs played around this day last year.
final homeMemoriesProvider = FutureProvider.autoDispose<List<TrackInfo>>((ref) {
  ref.watch(homeRefreshProvider);
  final store = ref.read(homeStoreProvider);
  final window = memoriesWindow(ref.read(homeClockProvider)());
  return _tracked(ref, 'memories', () async {
    final ids = await store.memoryTrackIds(
      window.start,
      window.end,
      homeShelfLimit,
    );
    return store.trackInfos(ids);
  });
}, retry: (_, _) => null);

/// Library albums by their newest play.
final homeAlbumsProvider = FutureProvider.autoDispose<List<AlbumSummary>>((
  ref,
) {
  ref.watch(homeRefreshProvider);
  final store = ref.read(homeStoreProvider);
  return _tracked(ref, 'albums', () async {
    final keys = await store.recentAlbumKeys(homeShelfLimit);
    return store.albumSummaries(keys);
  });
}, retry: (_, _) => null);

/// Library artists by their newest play.
final homeArtistsProvider = FutureProvider.autoDispose<List<ArtistSummary>>((
  ref,
) {
  ref.watch(homeRefreshProvider);
  final store = ref.read(homeStoreProvider);
  return _tracked(ref, 'artists', () async {
    final keys = await store.recentArtistKeys(homeShelfLimit);
    return store.artistSummaries(keys);
  });
}, retry: (_, _) => null);
