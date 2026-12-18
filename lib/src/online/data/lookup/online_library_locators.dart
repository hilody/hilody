import 'package:drift/drift.dart';

import '../../../database/app_database.dart';
import '../../../database/tables.dart' show TrackStatus;

const _chunk = 500;

/// Read-only: which online tracks of one source are currently in the library.
class OnlineLibraryLocators {
  OnlineLibraryLocators(this._db);

  final AppDatabase _db;

  /// The locators (`tracks.locator`) among [locators] whose live source is
  /// [sourceUid] and whose row has `status = 'remote'` and `in_library = 1`.
  Future<Set<String>> read(String sourceUid, Iterable<String> locators) async {
    final unique = locators.toSet().toList();
    if (unique.isEmpty) return const {};
    final out = <String>{};
    for (var i = 0; i < unique.length; i += _chunk) {
      final end = i + _chunk > unique.length ? unique.length : i + _chunk;
      final part = unique.sublist(i, end);
      final marks = List.filled(part.length, '?').join(', ');
      final rows = await _db
          .customSelect(
            'SELECT t.locator FROM tracks t '
            'JOIN sources s ON s.id = t.source_id '
            'WHERE s.uid = ? AND s.deleted_at IS NULL '
            'AND t.status = ? AND t.in_library = 1 '
            'AND t.locator IN ($marks)',
            variables: [
              Variable.withString(sourceUid),
              Variable.withString(TrackStatus.remote),
              for (final locator in part) Variable.withString(locator),
            ],
            readsFrom: {_db.tracks, _db.sources},
          )
          .get();
      for (final row in rows) {
        out.add(row.read<String>('locator'));
      }
    }
    return out;
  }
}
