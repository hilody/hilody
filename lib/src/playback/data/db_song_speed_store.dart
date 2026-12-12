import 'package:drift/drift.dart';
import 'package:logging/logging.dart';

import '../../database/app_database.dart';
import '../../database/tables.dart';
import '../../media/domain/track_id.dart';
import '../domain/playback_speed.dart';
import '../domain/song_speed_store.dart';

final _log = Logger('song_speed');

/// [SongSpeedStore] on the `song_speeds` table.
///
/// On the app's file database, writes reach the database in call order even
/// when the caller does not await them. An in-memory database does not promise
/// this: a write issued just as another caller's transaction ends can overtake
/// waiting writes. A caller that depends on the order awaits each write.
class DbSongSpeedStore implements SongSpeedStore {
  DbSongSpeedStore(this._db, {this._now = DateTime.now});

  final AppDatabase _db;
  final DateTime Function() _now;

  @override
  Future<Map<TrackId, double>> loadAll() async {
    final rows = await _db.select(_db.songSpeeds).get();
    return {
      for (final r in rows)
        TrackId(r.trackId): PlaybackSpeed.fromSteps(
          // Percent to grid steps (5 % each); an out-of-grid value is moved.
          (r.speedPct * PlaybackSpeed.stepsPerUnit / 100).round(),
        ),
    };
  }

  @override
  Future<bool> set(TrackId id, double speed) async {
    // snap() would turn a non-finite value into 1x, a speed nobody chose.
    if (!speed.isFinite) return false;
    // 1.15 * 100 is 114.99999999999999: round, never truncate.
    try {
      final pct = (PlaybackSpeed.snap(speed) * 100).round();
      await _db
          .into(_db.songSpeeds)
          .insertOnConflictUpdate(
            SongSpeedsCompanion.insert(
              trackId: Value(id.value),
              speedPct: pct,
              updatedAt: _now().millisecondsSinceEpoch,
            ),
          );
      return true;
    } on Object catch (e) {
      _log.warning('Song speed write failed: ${e.runtimeType}');
      return false;
    }
  }

  @override
  Future<bool> clear(TrackId id) async {
    try {
      await (_db.delete(
        _db.songSpeeds,
      )..where((t) => t.trackId.equals(id.value))).go();
      return true;
    } on Object catch (e) {
      _log.warning('Song speed clear failed: ${e.runtimeType}');
      return false;
    }
  }
}
