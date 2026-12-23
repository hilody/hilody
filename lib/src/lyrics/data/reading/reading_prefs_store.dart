import 'dart:async';

import 'package:drift/drift.dart';
import 'package:logging/logging.dart';

import '../../../database/app_database.dart';
import '../../../database/tables.dart';
import '../../../media/domain/track_id.dart';
import '../../domain/reading/reading_prefs.dart';

final _log = Logger('reading_prefs');

/// Per-track transliteration overrides stored in `track_reading_prefs`.
/// No row = global settings apply.
class ReadingPrefsStore {
  ReadingPrefsStore(this._db);

  final AppDatabase _db;

  /// Watches the override for [id]; emits [TrackReadingOverride.empty] when no
  /// row exists. Database errors are logged (type only) and forwarded.
  Stream<TrackReadingOverride> watch(TrackId id) =>
      (_db.select(_db.trackReadingPrefs)
            ..where((t) => t.trackId.equals(id.value)))
          .watchSingleOrNull()
          .map(_fromRow)
          .transform(
            StreamTransformer<
              TrackReadingOverride,
              TrackReadingOverride
            >.fromHandlers(
              handleError: (e, st, sink) {
                _log.warning('Reading pref watch failed: ${e.runtimeType}');
                sink.addError(e, st);
              },
            ),
          );

  /// Applies [change] to the stored override of [id] in one transaction, so
  /// two quick edits cannot undo each other. Returns `false` when not saved.
  Future<bool> update(
    TrackId id,
    TrackReadingOverride Function(TrackReadingOverride current) change, {
    required int now,
  }) async {
    try {
      return await _db.transaction(() async {
        final row = await (_db.select(
          _db.trackReadingPrefs,
        )..where((t) => t.trackId.equals(id.value))).getSingleOrNull();
        return setOverride(id, change(_fromRow(row)), now: now);
      });
    } on Object catch (e) {
      _log.warning('Reading pref update failed: ${e.runtimeType}');
      return false;
    }
  }

  /// Persists [override] for [id]; an empty override removes the row.
  /// Throws [ArgumentError] for an unknown non-null [TrackReadingOverride.style].
  /// Returns `false` if the database rejects the write (logged, type only).
  Future<bool> setOverride(
    TrackId id,
    TrackReadingOverride override, {
    required int now,
  }) async {
    final style = override.style;
    if (style != null && !readingStyleNames.contains(style)) {
      throw ArgumentError.value(style, 'style', 'not a valid reading style');
    }
    try {
      if (override.isEmpty) {
        await (_db.delete(
          _db.trackReadingPrefs,
        )..where((t) => t.trackId.equals(id.value))).go();
      } else {
        await _db
            .into(_db.trackReadingPrefs)
            .insertOnConflictUpdate(
              TrackReadingPrefsCompanion.insert(
                trackId: Value(id.value),
                enabled: Value(override.enabled),
                style: Value(style),
                source: Value(override.source?.name),
                aiPlugin: Value(override.aiPlugin?.installId),
                aiPluginInstalledAt: Value(override.aiPlugin?.installedAt),
                updatedAt: now,
              ),
            );
      }
      return true;
    } on Object catch (e) {
      _log.warning('Reading pref write failed: ${e.runtimeType}');
      return false;
    }
  }

  static TrackReadingOverride _fromRow(TrackReadingPref? row) {
    if (row == null) return TrackReadingOverride.empty;
    return TrackReadingOverride(
      enabled: row.enabled,
      // A name this build does not know would make every later write throw.
      style: readingStyleNames.contains(row.style) ? row.style : null,
      source: _parseSource(row.source),
      aiPlugin: switch ((row.aiPlugin, row.aiPluginInstalledAt)) {
        (final String id, final int at) => (installId: id, installedAt: at),
        _ => null,
      },
    );
  }

  static ReadingSourceMode? _parseSource(String? raw) {
    if (raw == null) return null;
    for (final v in ReadingSourceMode.values) {
      if (v.name == raw) return v;
    }
    return null;
  }
}
