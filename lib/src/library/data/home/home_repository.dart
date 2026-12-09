import '../../../database/database.dart';
import '../../../media/domain/track_id.dart';
import '../../../media/domain/track_info.dart';
import '../../../playback/data/track_info_rows.dart';
import '../../domain/browse/browse_items.dart';
import '../../domain/home/home_store.dart';
import '../history/history_watch.dart';
import 'home_reads.dart';

/// [HomeStore] over `play_stats`, `play_log` and `tracks`. Reads only.
class HomeRepository implements HomeStore {
  HomeRepository(this._db);

  final AppDatabase _db;

  @override
  Future<List<TrackId>> recentTrackIds(int limit) => readRecentIds(_db, limit);

  @override
  Future<List<TrackId>> memoryTrackIds(int start, int end, int limit) =>
      readMemoryIds(_db, start, end, limit);

  @override
  Future<List<TrackId>> addedTrackIds({
    int? since,
    int? until,
    required int limit,
  }) => readAddedIds(_db, since: since, until: until, limit: limit);

  @override
  Future<({int first, int last})?> addedBounds() => readAddedBounds(_db);

  @override
  Future<Set<DateTime>> addedDays(int start, int end) =>
      readAddedDays(_db, start, end);

  @override
  Future<int?> newestAddedAt() => readNewestAddedAt(_db);

  @override
  Future<bool> hasTracks() => readHasTracks(_db);

  @override
  Future<List<String>> recentAlbumKeys(int limit) =>
      readRecentAlbumKeys(_db, limit);

  @override
  Future<List<String>> recentArtistKeys(int limit) =>
      readRecentArtistKeys(_db, limit);

  @override
  Future<List<TrackInfo>> trackInfos(List<TrackId> ids) =>
      loadTrackInfos(_db, ids);

  @override
  Future<List<AlbumSummary>> albumSummaries(List<String> keys) =>
      readAlbumSummaries(_db, keys);

  @override
  Future<List<ArtistSummary>> artistSummaries(List<String> keys) =>
      readArtistSummaries(_db, keys);

  @override
  Stream<void> watchPlays() => watchPlayLog(_db).map((_) {});

  @override
  Stream<void> watchTracks() => _db.tableUpdates(trackChanges).map((_) {});
}
