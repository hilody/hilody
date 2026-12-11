import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../database/state/database_providers.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../../playback/data/track_info_rows.dart';
import '../../data/browse/scope_sql.dart';
import '../../data/browse/song_ids_query.dart';
import '../../data/browse/song_sections_query.dart';
import '../../data/browse/throttled_query.dart';
import '../../domain/browse/list_sort.dart';
import '../../domain/browse/sort_order.dart';
import '../../domain/browse/song_scope.dart';

/// Minimum gap between reloads of a list; tests override it.
final browseRefreshIntervalProvider = Provider<Duration>(
  (ref) => browseRefreshInterval,
);

/// Minimum gap between reloads of the folder tree; tests override it.
final folderRefreshIntervalProvider = Provider<Duration>(
  (ref) => folderRefreshInterval,
);

/// Reads the rows of a page of ids for a [TrackWindow]; tests override it.
typedef TrackRowLoader = Future<List<TrackInfo>> Function(List<TrackId> ids);

final trackRowLoaderProvider = Provider<TrackRowLoader>((ref) {
  final db = ref.watch(appDatabaseProvider);
  return (ids) => loadTrackInfos(db, ids);
});

/// What a song list shows: which tracks, in which order, narrowed by text.
typedef SongListKey = ({SongScope scope, SortOrder sort, String filter});

/// Ordered visible track ids of a list and where each group starts, read
/// together in one transaction. Reloads while a scan writes (at most once per
/// refresh interval) and re-emits only when the ids or the groups changed.
/// Play counts are watched only when the list is sorted by them, so playback
/// does not refresh the others.
final songListDataProvider = StreamProvider.family<SongListData, SongListKey>((
  ref,
  key,
) {
  final db = ref.watch(appDatabaseProvider);
  return throttledQuery(
    db,
    {
      db.tracks,
      ...scopeTables(db, key.scope),
      if (key.sort.contains(SortCriterion.playCount)) db.playStats,
    },
    () => songListData(db, key.scope, key.sort, key.filter),
    interval: ref.watch(browseRefreshIntervalProvider),
  );
}, isAutoDispose: true);

/// Ordered visible track ids of a list: [songListDataProvider] without the
/// groups, so a page that needs only the ids runs the same single query as one
/// that also needs the groups. Re-emits only when the ids changed (a change
/// of groups alone is not an id change). One-shot readers (a play button) call
/// [songIds] directly instead of reading this provider's future.
final songIdsProvider = StreamProvider.family<List<TrackId>, SongListKey>((
  ref,
  key,
) {
  final out = StreamController<List<TrackId>>();
  List<TrackId>? last;
  ref.listen<AsyncValue<SongListData>>(songListDataProvider(key), (_, next) {
    if (out.isClosed) return;
    switch (next) {
      case AsyncData(:final value):
        final prev = last;
        if (prev != null && listEquals(prev, value.ids)) return;
        out.add(last = value.ids);
      case AsyncError(:final error, :final stackTrace):
        last = null;
        out.addError(error, stackTrace);
      case AsyncLoading():
        break;
    }
  }, fireImmediately: true);
  ref.onDispose(out.close);
  return out.stream;
}, isAutoDispose: true);

/// Ticks (1, 2, 3, ...) after each throttled reload of the data song rows
/// show: a cover, title or artist can change while the id order stays as it
/// was, and the ids provider drops such an emission. A song list calls
/// `TrackWindow.invalidate` on every tick. Never deduplicated.
final songRowsRevisionProvider = StreamProvider.autoDispose<int>((ref) {
  final db = ref.watch(appDatabaseProvider);
  var revision = 0;
  return throttledQuery(
    db,
    {db.tracks, db.trackArtists},
    () async => ++revision,
    interval: ref.watch(browseRefreshIntervalProvider),
    equals: (_, _) => false,
  );
});

/// Number of visible tracks of a scope, ignoring any filter ("6 / 34").
final songCountProvider = StreamProvider.family<int, SongScope>((ref, scope) {
  final db = ref.watch(appDatabaseProvider);
  return throttledQuery(
    db,
    {db.tracks, ...scopeTables(db, scope)},
    () => songCount(db, scope),
    interval: ref.watch(browseRefreshIntervalProvider),
  );
}, isAutoDispose: true);
