import 'package:drift/drift.dart';

import '../../../database/app_database.dart';
import '../../../database/fts_query.dart';
import '../../../database/track_visibility.dart';
import '../../../media/domain/library_keys.dart';
import '../../domain/search/track_hit.dart';
import '../../domain/search/track_search.dart';
import 'source_kind_where.dart';
import 'track_lookup_query.dart';

/// bm25 weight of each `track_search` column, in column order: title, artist,
/// album, album artist, genre, composer. A higher weight ranks a match in
/// that column first, so a composer-only match comes last.
const String trackSearchWeights = '10.0, 6.0, 4.0, 3.0, 1.0, 0.5';

/// [TrackSearch] over the `track_search` FTS5 table.
class TrackSearchQuery implements TrackSearch {
  TrackSearchQuery(this._db, {this.kinds});

  final AppDatabase _db;

  /// Only tracks of these source kinds are found; null = every kind.
  final Set<String>? kinds;

  @override
  Future<({List<TrackHit> rows, int total})> searchTracks(
    String query, {
    int offset = 0,
    int limit = trackSearchMaxLimit,
  }) async {
    final match = ftsPrefixQuery(capSearchQuery(searchForm(query)));
    if (match == null) return (rows: <TrackHit>[], total: 0);
    final ofKind = sourceKindWhere('t', await narrowingKinds(_db, kinds));
    final from =
        'FROM track_search JOIN tracks t ON t.id = track_search.rowid '
        'WHERE track_search MATCH ? AND ${visibleTrackWhere('t')}${ofKind.sql}';
    // One transaction: a scan commit between the two reads cannot make the
    // total disagree with the page.
    return _db.transaction(() async {
      final totalRow = await _db
          .customSelect(
            'SELECT COUNT(*) AS n $from',
            variables: [Variable.withString(match), ...ofKind.variables],
            readsFrom: {_db.tracks},
          )
          .getSingle();
      final rows = await _db
          .customSelect(
            'SELECT t.id, t.title, t.artist, t.album, t.year $from '
            'ORDER BY bm25(track_search, $trackSearchWeights), t.title_sort, t.id '
            'LIMIT ? OFFSET ?',
            variables: [
              Variable.withString(match),
              ...ofKind.variables,
              Variable.withInt(limit.clamp(1, trackSearchMaxLimit)),
              Variable.withInt(offset < 0 ? 0 : offset),
            ],
            readsFrom: {_db.tracks},
          )
          .get();
      return (
        rows: [for (final r in rows) trackHitFromRow(r)],
        total: totalRow.read<int>('n'),
      );
    });
  }
}

/// The first [trackSearchMaxWords] words of [folded], at most
/// [trackSearchMaxChars] characters: an AND of thousands of prefix terms
/// would hold the single database connection for seconds.
String capSearchQuery(String folded) {
  final head = folded.length > trackSearchMaxChars
      ? folded.substring(0, trackSearchMaxChars)
      : folded;
  final words = head.split(RegExp(r'\s+')).where((w) => w.isNotEmpty);
  return words.take(trackSearchMaxWords).join(' ');
}
