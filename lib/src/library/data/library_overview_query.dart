import 'package:drift/drift.dart';

import '../../database/database.dart';
import '../domain/overview/library_overview.dart';
import '../domain/playlists/playlist_ids.dart';
import 'playlists/playlist_sql.dart';
import 'scan/library_counts.dart';
import 'search/source_kind_where.dart';

/// Total duration of the visible tracks: the one scan of the overview that
/// reads a wide column (a plan test pins it).
final String overviewDurationSql =
    'SELECT COALESCE(SUM(t.duration_ms), 0) FROM tracks t '
    "WHERE ${visibleTrackWhere('t')}";

/// [LibraryOverviewReader] on the app database: one round trip.
class LibraryOverviewQuery implements LibraryOverviewReader {
  LibraryOverviewQuery(this._db, {this.kinds});

  final AppDatabase _db;

  /// Only tracks of these source kinds are counted; null = every kind.
  final Set<String>? kinds;

  @override
  Future<LibraryOverview> read() async {
    final ofKind = sourceKindWhere('t', await narrowingKinds(_db, kinds));
    final row = await _db
        .customSelect(
          'SELECT ${visibleCountsSelect(ofKind.sql)}, '
          '($overviewDurationSql${ofKind.sql}) AS duration, '
          // Same set `list_playlists` offers, without Favorites.
          '(SELECT COUNT(*) FROM playlists WHERE uid != ? '
          'AND $writablePlaylistPredicate) AS playlists',
          variables: [
            // Tracks, albums, artists and duration.
            for (var i = 0; i < 4; i++) ...ofKind.variables,
            Variable.withString(PlaylistUids.favorites),
          ],
          readsFrom: {_db.tracks, _db.trackArtists, _db.playlists},
        )
        .getSingle();
    return LibraryOverview(
      songs: row.read<int>('tracks'),
      albums: row.read<int>('albums'),
      artists: row.read<int>('artists'),
      playlists: row.read<int>('playlists'),
      totalDurationMs: row.read<int>('duration'),
    );
  }
}
