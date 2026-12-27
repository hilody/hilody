import 'package:drift/drift.dart';

import '../../../database/app_database.dart';
import '../../domain/search/ai_source_filter.dart';
import 'source_kind_where.dart';

/// Ids per statement, matching the 500-id SQLite batch limit.
const int _chunk = 500;

/// [AiSourceFilter] over the app database: every source kind outside [kinds]
/// is kept from the AI.
class AiSourceFilterQuery implements AiSourceFilter {
  AiSourceFilterQuery(this._db, this.kinds);

  final AppDatabase _db;
  final Set<String> kinds;

  /// Whether any source is kept from the AI; without one no track is read.
  Future<bool> _keepsAny() async => await narrowingKinds(_db, kinds) != null;

  @override
  Future<Set<int>> blockedOf(List<int> ids) async {
    if (!await _keepsAny()) return const {};
    final kept = sourceKindWhere('t', kinds, others: true);
    final blocked = <int>{};
    for (var i = 0; i < ids.length; i += _chunk) {
      final end = i + _chunk > ids.length ? ids.length : i + _chunk;
      final chunk = ids.sublist(i, end);
      final rows = await _db
          .customSelect(
            'SELECT t.id FROM tracks t '
            'WHERE t.id IN (${List.filled(chunk.length, '?').join(',')})'
            '${kept.sql}',
            variables: [
              for (final id in chunk) Variable.withInt(id),
              ...kept.variables,
            ],
          )
          .get();
      blocked.addAll([for (final r in rows) r.read<int>('id')]);
    }
    return blocked;
  }

  @override
  Future<bool> anyBlocked() async {
    if (!await _keepsAny()) return false;
    final kept = sourceKindWhere('t', kinds, others: true);
    final rows = await _db
        .customSelect(
          'SELECT 1 FROM tracks t WHERE 1${kept.sql} LIMIT 1',
          variables: kept.variables,
        )
        .get();
    return rows.isNotEmpty;
  }

  @override
  Future<Map<String, int>> blockedPlaylistCounts() async {
    if (!await _keepsAny()) return const {};
    final kept = sourceKindWhere('t', kinds, others: true);
    // The same entries the playlist summaries count.
    final rows = await _db
        .customSelect(
          'SELECT p.uid, COUNT(DISTINCT e.track_id) AS n FROM playlists p '
          'JOIN playlist_entries e ON e.playlist_id = p.id '
          'JOIN tracks t ON t.id = e.track_id '
          'WHERE e.deleted_at IS NULL '
          "AND (p.kind IS NOT 'favorites' OR t.dup_hidden = 0)"
          '${kept.sql} GROUP BY p.uid',
          variables: kept.variables,
        )
        .get();
    return {for (final r in rows) r.read<String>('uid'): r.read<int>('n')};
  }
}
