import 'package:drift/drift.dart';

import '../../../database/database.dart';
import '../../../database/playlist_entry_sql.dart' show jsonList;
import '../../../media/domain/library_keys.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/browse/browse_items.dart';
import '../../domain/history/history_days.dart';
import '../../domain/home/home_limits.dart';
import '../browse/album_artist_queries.dart';
import 'home_sql.dart';

Variable<int> _i(int v) => Variable.withInt(v);
Variable<int> _n(int? v) =>
    v == null ? const Variable<int>(null) : Variable.withInt(v);

Future<List<TrackId>> readRecentIds(AppDatabase db, int limit) async {
  final rows = await db
      .customSelect(homeRecentSql, variables: [_i(limit)])
      .get();
  return [for (final r in rows) TrackId(r.read<int>('id'))];
}

Future<List<TrackId>> readMemoryIds(
  AppDatabase db,
  int start,
  int end,
  int limit,
) async {
  final rows = await db
      .customSelect(homeMemoriesSql, variables: [_i(start), _i(end), _i(limit)])
      .get();
  return [for (final r in rows) TrackId(r.read<int>('id'))];
}

Future<List<TrackId>> readAddedIds(
  AppDatabase db, {
  int? since,
  int? until,
  required int limit,
}) async {
  final rows = await db
      .customSelect(homeAddedSql, variables: [_n(since), _n(until), _i(limit)])
      .get();
  return [for (final r in rows) TrackId(r.read<int>('id'))];
}

Future<int?> readNewestAddedAt(AppDatabase db) async {
  final row = await db.customSelect(homeNewestAddedSql).getSingleOrNull();
  return row?.read<int>('at');
}

Future<({int first, int last})?> readAddedBounds(AppDatabase db) async {
  final newest = await readNewestAddedAt(db);
  if (newest == null) return null;
  final oldest = await db.customSelect(homeOldestAddedSql).getSingleOrNull();
  final first = oldest?.read<int>('at');
  return first == null ? null : (first: first, last: newest);
}

Future<bool> readHasTracks(AppDatabase db) async {
  final row = await db.customSelect(homeHasTracksSql).getSingle();
  return row.read<int>('has_tracks') == 1;
}

/// Local days of `[start, end)` with a library song added: one `EXISTS` probe
/// per day.
Future<Set<DateTime>> readAddedDays(AppDatabase db, int start, int end) async {
  final first = localDay(DateTime.fromMillisecondsSinceEpoch(start));
  final stop = DateTime.fromMillisecondsSinceEpoch(end);
  final pairs = <List<int>>[];
  final days = <int, DateTime>{};
  for (var d = first; d.isBefore(stop); d = addDays(d, 1)) {
    final from = d.millisecondsSinceEpoch;
    pairs.add([from, addDays(d, 1).millisecondsSinceEpoch]);
    days[from] = d;
  }
  if (pairs.isEmpty) return const {};
  final rows = await db
      .customSelect(homeAddedDaysSql, variables: [jsonList(pairs)])
      .get();
  return {
    for (final r in rows)
      if (r.read<int>('has_added') == 1) days[r.read<int>('day_start')]!,
  };
}

Future<List<String>> readRecentAlbumKeys(AppDatabase db, int limit) async {
  final rows = await db
      .customSelect(
        homeAlbumKeysSql,
        variables: [_i(homeRecencyCap), _i(limit)],
      )
      .get();
  return [
    for (final r in rows)
      AlbumKey(
        r.read<String>('artist_key'),
        r.read<String>('title_key'),
      ).encode(),
  ];
}

Future<List<String>> readRecentArtistKeys(AppDatabase db, int limit) async {
  final rows = await db
      .customSelect(
        homeArtistKeysSql,
        variables: [_i(homeRecencyCap), _i(limit)],
      )
      .get();
  return [for (final r in rows) ArtistKey(r.read<String>('key')).encode()];
}

/// Album summaries of [keys] in the order of [keys]; a gone key is dropped.
Future<List<AlbumSummary>> readAlbumSummaries(
  AppDatabase db,
  List<String> keys,
) async {
  final byKey = {for (final a in await albumSummariesFor(db, keys)) a.key: a};
  return [for (final k in keys) ?byKey[k]];
}

/// Artist cards of [keys] (key, name, song count, photo) in the order of
/// [keys]; a gone key is dropped.
Future<List<ArtistSummary>> readArtistSummaries(
  AppDatabase db,
  List<String> keys,
) async {
  final byKey = {for (final a in await artistCardsFor(db, keys)) a.key: a};
  return [for (final k in keys) ?byKey[k]];
}
