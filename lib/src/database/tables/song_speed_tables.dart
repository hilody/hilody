import 'package:drift/drift.dart';

import 'library_track_tables.dart';

/// The playback speed the user chose for one song. No row = the global speed
/// applies. Not an owned child of `tracks` (see `trackOwnedChildTables`): a
/// song with its own speed is kept by the track GC like a rated one.
///
/// The value is a whole percent of normal speed (115 = 1.15x), so it needs no
/// float comparison; the store snaps to the playback grid before writing.
@DataClassName('SongSpeedRow')
class SongSpeeds extends Table {
  IntColumn get trackId =>
      integer().references(Tracks, #id, onDelete: KeyAction.restrict)();

  IntColumn get speedPct =>
      integer()
      // A drift column check refers to its own column.
      // ignore: recursive_getters
      .check(speedPct.isBetweenValues(50, 200))();

  /// Epoch ms of the last write.
  IntColumn get updatedAt => integer()();

  @override
  Set<Column> get primaryKey => {trackId};
}
