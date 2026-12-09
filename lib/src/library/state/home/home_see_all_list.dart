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
    this.ready = false,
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

  /// The list was read at least once (an empty list that was read is empty,
  /// not unread).
  final bool ready;

  /// More keys wait to be loaded.
  bool get hasMore => loaded < keys.length;

  HomeSeeAllState<K, T> copyWith({
    List<K>? keys,
    List<T>? rows,
    int? loaded,
    bool? loading,
    bool? failed,
    bool? ready,
  }) => HomeSeeAllState(
    keys: keys ?? this.keys,
    rows: rows ?? this.rows,
    loaded: loaded ?? this.loaded,
    loading: loading ?? this.loading,
    failed: failed ?? this.failed,
    ready: ready ?? this.ready,
  );
}

/// Base of the four see-all lists: one read of the capped key list, then the
/// rows in pages of [homeSeeAllPage] as the page scrolls. No OFFSET anywhere.
///
/// **One owner.** Only one read touches the state at a time, run by a single
/// loop ([_run]). `loadNext()`, `retry()` and a change of the Home refresh
/// version never start a read of their own: they record what is wanted (more
/// rows, a refresh) and the loop does it, in this order: the first read, a
/// refresh, a page. A refresh reads the key list again and as many rows as
/// are wanted (`max(shown, asked for)`) as one tracked read and replaces
/// keys and rows together, so the list is never a mix of two versions, a list
/// that shrank is simply shorter, and a page asked for while a refresh runs
/// is part of it. A page is read for keys of the list it was asked from,
/// since nothing can replace the list meanwhile. Answers are applied before
/// the next bump (see [HomeRefresh]); a refresh of a list that was read keeps
/// what is shown until its answer arrives, also when it is empty or the read
/// fails.
abstract class HomeSeeAllList<K, T> extends Notifier<HomeSeeAllState<K, T>> {
  /// The capped key list, in play order.
  Future<List<K>> readKeys(HomeStore store);

  /// The rows of [keys] in their order; a key with no row is left out.
  Future<List<T>> readRows(HomeStore store, List<K> keys);

  /// The key a row came from.
  K keyOf(T row);

  /// Rows the page wants shown (absolute); 0 = the first page only.
  int _wanted = 0;
  bool _refreshWanted = false;
  Future<void>? _loop;

  HomeStore get _store => ref.read(homeStoreProvider);

  @override
  HomeSeeAllState<K, T> build() {
    ref.listen(homeRefreshProvider, (_, _) {
      _refreshWanted = true;
      unawaited(_run());
    });
    // Reads begin after build returns, so `state` exists for them.
    Future.microtask(() {
      if (ref.mounted) unawaited(_run());
    });
    return const HomeSeeAllState();
  }

  /// Wants the next page; completes when everything wanted is read. Does
  /// nothing at the end of the list or after a failure ([retry] asks again).
  Future<void> loadNext() async {
    final s = state;
    if (!s.ready || s.failed || !s.hasMore) {
      await _loop;
      return;
    }
    _wanted = math.max(
      _wanted,
      math.min(s.loaded + homeSeeAllPage, s.keys.length),
    );
    if (_loop == null) state = s.copyWith(loading: true);
    await _run();
  }

  /// Asks again after a failed read.
  Future<void> retry() async {
    final s = state;
    if (!s.failed) return;
    state = s.copyWith(failed: false, loading: true);
    if (s.ready) {
      _wanted = math.min(s.loaded + homeSeeAllPage, s.keys.length);
    }
    await _run();
  }

  Future<void> _run() => _loop ??= _loopBody().whenComplete(() => _loop = null);

  Future<void> _loopBody() async {
    while (ref.mounted) {
      final s = state;
      // A failed list waits for `retry()`, but a refresh that is wanted still
      // runs: a success repairs it, another failure leaves it failed.
      if (s.failed && !_refreshWanted) return;
      if (!s.ready || _refreshWanted) {
        _refreshWanted = false;
        final ok = await _readAll(s);
        if (!ok) return;
      } else if (_wanted > s.loaded && s.hasMore) {
        final ok = await _readPage(s);
        if (!ok) return;
      } else {
        if (s.loading) state = s.copyWith(loading: false);
        return;
      }
    }
  }

  /// The key list and the first rows, as one read: the first one, or a
  /// refresh. Returns false when the loop must stop (a first read failed).
  Future<bool> _readAll(HomeSeeAllState<K, T> before) async {
    final refresh = before.ready;
    final want = refresh
        ? math.max(math.max(before.loaded, _wanted), homeSeeAllPage)
        : homeSeeAllPage;
    if (!refresh) state = before.copyWith(loading: true, failed: false);
    try {
      final read = await ref
          .read(homeRefreshProvider.notifier)
          .track(() => _readState(want));
      if (!ref.mounted) return false;
      // Before the state: a listener that asks for more rows when the state
      // changes must not have its request overwritten.
      if (_wanted <= want) _wanted = read.loaded;
      state = read;
      return true;
    } on Object catch (e) {
      if (!ref.mounted) return false;
      _log.warning('Reading a see-all list failed: ${e.runtimeType}');
      // A refresh keeps what is shown; only a list never read has failed.
      if (refresh) return true;
      state = before.copyWith(loading: false, failed: true);
      return false;
    }
  }

  /// The next rows of the list the page already has.
  Future<bool> _readPage(HomeSeeAllState<K, T> before) async {
    final end = math.min(before.keys.length, _wanted);
    final asked = before.keys.sublist(before.loaded, end);
    try {
      final rows = await ref
          .read(homeRefreshProvider.notifier)
          .track(() => readRows(_store, asked));
      if (!ref.mounted) return false;
      final kept = _existing(asked, rows);
      final next = HomeSeeAllState<K, T>(
        keys: [
          ...before.keys.sublist(0, before.loaded),
          ...kept,
          ...before.keys.sublist(end),
        ],
        rows: [...before.rows, ...rows],
        loaded: before.loaded + kept.length,
        loading: false,
        ready: true,
      );
      // Before the state, as in `_readAll`.
      if (_wanted <= end) _wanted = next.loaded;
      state = next;
      return true;
    } on Object catch (e) {
      if (!ref.mounted) return false;
      _log.warning('Reading a see-all page failed: ${e.runtimeType}');
      _wanted = before.loaded;
      state = before.copyWith(loading: false, failed: true);
      return false;
    }
  }

  /// The key list and the rows of its first [want] keys, as one state. A key
  /// whose row is gone is dropped from the list.
  Future<HomeSeeAllState<K, T>> _readState(int want) async {
    final keys = await readKeys(_store);
    final end = math.min(keys.length, want);
    if (end == 0) {
      return HomeSeeAllState(keys: keys, loading: false, ready: true);
    }
    final asked = keys.sublist(0, end);
    final rows = await readRows(_store, asked);
    final kept = _existing(asked, rows);
    return HomeSeeAllState(
      keys: [...kept, ...keys.sublist(end)],
      rows: rows,
      loaded: kept.length,
      loading: false,
      ready: true,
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
