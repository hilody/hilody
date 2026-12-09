import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../domain/browse/browse_items.dart';
import '../../domain/home/home_limits.dart';
import '../../domain/home/home_store.dart';
import '../../domain/home/home_windows.dart';
import 'home_refresh.dart';
import 'home_store_provider.dart';

final _log = Logger('library.home');

/// One see-all page: the capped list of keys, and the rows loaded so far.
///
/// [keys] is everything the page holds (at most [homeSeeAllCap]) in play
/// order: its length is the count in the header, and play / shuffle start all
/// of it, loaded or not. [rows] are the first [loaded] keys that still
/// exist.
class HomeSeeAllState<K, T> {
  const HomeSeeAllState({
    this.keys = const [],
    this.rows = const [],
    this.loaded = 0,
    this.loading = true,
    this.failed = false,
  });

  final List<K> keys;
  final List<T> rows;

  /// How many of [keys] the [rows] cover (rows that vanished are dropped
  /// from both, so [rows] and the first [loaded] keys match).
  final int loaded;

  /// The first read, or the next page, is running.
  final bool loading;

  /// The last page read failed; [HomeSeeAllList.retry] asks again.
  final bool failed;

  /// More keys wait to be loaded.
  bool get hasMore => loaded < keys.length;

  HomeSeeAllState<K, T> copyWith({
    List<K>? keys,
    List<T>? rows,
    int? loaded,
    bool? loading,
    bool? failed,
  }) => HomeSeeAllState(
    keys: keys ?? this.keys,
    rows: rows ?? this.rows,
    loaded: loaded ?? this.loaded,
    loading: loading ?? this.loading,
    failed: failed ?? this.failed,
  );
}

/// Base of the four see-all lists: one read of the capped key list, then the
/// rows in pages of [homeSeeAllPage] as the page scrolls. A change of the
/// Home refresh version reads the key list and the loaded pages again and
/// swaps them in one go; a generation counter drops an answer that a newer
/// read replaced. No OFFSET anywhere.
abstract class HomeSeeAllList<K, T> extends Notifier<HomeSeeAllState<K, T>> {
  /// The capped key list, in play order.
  Future<List<K>> readKeys(HomeStore store);

  /// The rows of [keys] in their order; a key with no row is left out.
  Future<List<T>> readRows(HomeStore store, List<K> keys);

  /// The key a row came from.
  K keyOf(T row);

  int _generation = 0;

  HomeStore get _store => ref.read(homeStoreProvider);

  @override
  HomeSeeAllState<K, T> build() {
    ref.listen(homeRefreshProvider, (_, _) => unawaited(_refresh()));
    // Reads begin after build returns, so `state` exists for them.
    Future.microtask(() {
      if (ref.mounted) unawaited(_first());
    });
    return const HomeSeeAllState();
  }

  /// Loads the next page; does nothing while a read runs or at the end.
  Future<void> loadNext() async {
    final s = state;
    if (s.loading || s.failed || !s.hasMore) return;
    await _page();
  }

  /// Asks again after a failed read.
  Future<void> retry() async {
    if (!state.failed) return;
    state = state.copyWith(failed: false, loading: true);
    if (state.keys.isEmpty) {
      await _first();
    } else {
      await _page();
    }
  }

  Future<void> _first() async {
    final gen = ++_generation;
    state = state.copyWith(loading: true, failed: false);
    try {
      final read = await _readState(homeSeeAllPage);
      if (gen != _generation || !ref.mounted) return;
      state = read;
    } on Object catch (e) {
      if (gen != _generation || !ref.mounted) return;
      _log.warning('Reading a see-all list failed: ${e.runtimeType}');
      state = state.copyWith(loading: false, failed: true);
    }
  }

  Future<void> _page() async {
    final gen = _generation;
    final s = state;
    state = s.copyWith(loading: true);
    final end = math.min(s.keys.length, s.loaded + homeSeeAllPage);
    final asked = s.keys.sublist(s.loaded, end);
    try {
      final rows = await ref
          .read(homeRefreshProvider.notifier)
          .track(readRows(_store, asked));
      if (gen != _generation || !ref.mounted) return;
      state = _merged(state, asked, rows, end);
    } on Object catch (e) {
      if (gen != _generation || !ref.mounted) return;
      _log.warning('Reading a see-all page failed: ${e.runtimeType}');
      state = state.copyWith(loading: false, failed: true);
    }
  }

  /// Read again after a bump: the key list, and as many rows as are shown.
  /// Rows stay on screen until the new ones are ready; a failure keeps them.
  Future<void> _refresh() async {
    final before = state;
    // Nothing shown yet: the first read is the one that matters.
    if (before.keys.isEmpty) {
      unawaited(_first());
      return;
    }
    final gen = ++_generation;
    try {
      final read = await _readState(math.max(before.loaded, homeSeeAllPage));
      if (gen != _generation || !ref.mounted) return;
      state = read;
    } on Object catch (e) {
      if (gen != _generation || !ref.mounted) return;
      _log.warning('Refreshing a see-all list failed: ${e.runtimeType}');
      state = state.copyWith(loading: false);
    }
  }

  /// The key list and the rows of its first [want] keys, as one state. Both
  /// reads are tracked. A key whose row is gone is dropped from the list.
  Future<HomeSeeAllState<K, T>> _readState(int want) async {
    final tracker = ref.read(homeRefreshProvider.notifier);
    final keys = await tracker.track(readKeys(_store));
    final end = math.min(keys.length, want);
    if (end == 0) return HomeSeeAllState(keys: keys, loading: false);
    final asked = keys.sublist(0, end);
    final rows = await tracker.track(readRows(_store, asked));
    final kept = _existing(asked, rows);
    return HomeSeeAllState(
      keys: [...kept, ...keys.sublist(end)],
      rows: rows,
      loaded: kept.length,
      loading: false,
    );
  }

  /// The keys of [asked] that have a row in [rows], in order.
  List<K> _existing(List<K> asked, List<T> rows) {
    final came = {for (final r in rows) keyOf(r)};
    return [
      for (final k in asked)
        if (came.contains(k)) k,
    ];
  }

  /// [now] with [rows] (the answer for [asked], the keys before [end]) added.
  /// A key whose row is gone is dropped from the key list too, so the count
  /// and what play / shuffle start follow what exists.
  HomeSeeAllState<K, T> _merged(
    HomeSeeAllState<K, T> now,
    List<K> asked,
    List<T> rows,
    int end,
  ) {
    final kept = _existing(asked, rows);
    return HomeSeeAllState(
      keys: [
        ...now.keys.sublist(0, now.loaded),
        ...kept,
        ...now.keys.sublist(end),
      ],
      rows: [...now.rows, ...rows],
      loaded: now.loaded + kept.length,
      loading: false,
    );
  }
}

// --- the four lists ---

/// Songs added in a range, newest first; `HomeAddedChoice` is the family key.
class HomeSeeAllAdded extends HomeSeeAllList<TrackId, TrackInfo> {
  HomeSeeAllAdded(this.choice);

  final HomeAddedChoice choice;

  @override
  Future<List<TrackId>> readKeys(HomeStore store) {
    final b = addedChoiceBounds(choice, ref.read(homeClockProvider)());
    return store.addedTrackIds(
      since: b.since,
      until: b.until,
      limit: homeSeeAllCap,
    );
  }

  @override
  Future<List<TrackInfo>> readRows(HomeStore store, List<TrackId> keys) =>
      store.trackInfos(keys);

  @override
  TrackId keyOf(TrackInfo row) => row.id;
}

/// Songs of the Kí ức window.
class HomeSeeAllMemories extends HomeSeeAllList<TrackId, TrackInfo> {
  @override
  Future<List<TrackId>> readKeys(HomeStore store) {
    final w = memoriesWindow(ref.read(homeClockProvider)());
    return store.memoryTrackIds(w.start, w.end, homeSeeAllCap);
  }

  @override
  Future<List<TrackInfo>> readRows(HomeStore store, List<TrackId> keys) =>
      store.trackInfos(keys);

  @override
  TrackId keyOf(TrackInfo row) => row.id;
}

/// Library albums by their newest play.
class HomeSeeAllAlbums extends HomeSeeAllList<String, AlbumSummary> {
  @override
  Future<List<String>> readKeys(HomeStore store) =>
      store.recentAlbumKeys(homeSeeAllCap);

  @override
  Future<List<AlbumSummary>> readRows(HomeStore store, List<String> keys) =>
      store.albumSummaries(keys);

  @override
  String keyOf(AlbumSummary row) => row.key;
}

/// Library artists by their newest play.
class HomeSeeAllArtists extends HomeSeeAllList<String, ArtistSummary> {
  @override
  Future<List<String>> readKeys(HomeStore store) =>
      store.recentArtistKeys(homeSeeAllCap);

  @override
  Future<List<ArtistSummary>> readRows(HomeStore store, List<String> keys) =>
      store.artistSummaries(keys);

  @override
  String keyOf(ArtistSummary row) => row.key;
}

final homeSeeAllAddedProvider = NotifierProvider.autoDispose
    .family<
      HomeSeeAllAdded,
      HomeSeeAllState<TrackId, TrackInfo>,
      HomeAddedChoice
    >(HomeSeeAllAdded.new);

final homeSeeAllMemoriesProvider =
    NotifierProvider.autoDispose<
      HomeSeeAllMemories,
      HomeSeeAllState<TrackId, TrackInfo>
    >(HomeSeeAllMemories.new);

final homeSeeAllAlbumsProvider =
    NotifierProvider.autoDispose<
      HomeSeeAllAlbums,
      HomeSeeAllState<String, AlbumSummary>
    >(HomeSeeAllAlbums.new);

final homeSeeAllArtistsProvider =
    NotifierProvider.autoDispose<
      HomeSeeAllArtists,
      HomeSeeAllState<String, ArtistSummary>
    >(HomeSeeAllArtists.new);
