import 'package:drift/drift.dart';

import '../../../database/app_database.dart';
import '../../../database/track_visibility.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/search/track_hit.dart';
import '../../domain/search/track_lookup.dart';
import 'source_kind_where.dart';

/// Ids per statement, matching the 500-id SQLite batch limit.
const int _chunk = 500;

/// [TrackLookup] over the app database, with the library lists' visibility.
class TrackLookupQuery implements TrackLookup {
  TrackLookupQuery(this._db, {this.kinds});

  final AppDatabase _db;

  /// Only tracks of these source kinds are found; null = every kind.
  final Set<String>? kinds;

  @override
  Future<({List<TrackHit> visible, List<int> absent})> visibleOf(
    List<int> ids,
  ) async {
    final r = await _lookup(ids, visibleTrackWhere('t'));
    return (visible: r.visible, absent: r.absent);
  }

  @override
  Future<({List<TrackHit> visible, List<int> absent})> playableOf(
    List<int> ids,
  ) async {
    final r = await _lookup(
      ids,
      '${playableTrackWhere('t')} AND t.dup_hidden = 0',
    );
    return (visible: r.visible, absent: r.absent);
  }

  @override
  Future<({List<TrackHit> visible, List<int> absent, int newToLibrary})>
  savableOf(List<int> ids) => _lookup(ids, savableTrackWhere('t'));

  Future<({List<TrackHit> visible, List<int> absent, int newToLibrary})>
  _lookup(List<int> ids, String where) async {
    final unique = ids.toSet().toList();
    final found = <int, ({TrackHit hit, bool inLibrary})>{};
    final ofKind = sourceKindWhere('t', await narrowingKinds(_db, kinds));
    for (var i = 0; i < unique.length; i += _chunk) {
      final end = i + _chunk > unique.length ? unique.length : i + _chunk;
      final chunk = unique.sublist(i, end);
      final rows = await _db
          .customSelect(
            'SELECT t.id, t.title, t.artist, t.album, t.year, t.lib '
            'FROM tracks t '
            'WHERE $where${ofKind.sql} '
            'AND t.id IN (${List.filled(chunk.length, '?').join(',')})',
            variables: [
              ...ofKind.variables,
              for (final id in chunk) Variable.withInt(id),
            ],
            readsFrom: {_db.tracks},
          )
          .get();
      for (final r in rows) {
        final id = r.read<int>('id');
        found[id] = (
          hit: trackHitFromRow(r),
          inLibrary: r.read<int>('lib') == 1,
        );
      }
    }
    var newToLibrary = 0;
    final visible = <TrackHit>[];
    final absent = <int>[];
    for (final id in unique) {
      final entry = found[id];
      if (entry != null) {
        visible.add(entry.hit);
        if (!entry.inLibrary) newToLibrary++;
      } else {
        absent.add(id);
      }
    }
    return (visible: visible, absent: absent, newToLibrary: newToLibrary);
  }
}

/// Reads a `TrackHit` from a row with `id, title, artist, album, year`.
TrackHit trackHitFromRow(QueryRow r) => TrackHit(
  id: TrackId(r.read<int>('id')),
  title: r.read<String>('title'),
  artist: r.readNullable<String>('artist'),
  album: r.readNullable<String>('album'),
  year: r.readNullable<int>('year'),
);
