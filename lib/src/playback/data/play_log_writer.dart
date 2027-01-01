import 'package:drift/drift.dart';

import '../../database/database.dart' show runPlayStatsBulk;
import '../../foundation/undo_break.dart';
import '../../foundation/ids/ulid.dart';
import '../../media/domain/play_context.dart';
import '../../media/domain/track_id.dart';

/// Writes listens to `play_log`. The stats triggers keep `play_stats` in
/// step; rows are only inserted and updated here, never replaced.
class PlayLogWriter {
  PlayLogWriter(this._db);

  final DatabaseConnectionUser _db;

  /// Inserts one counted listen and returns its row id.
  Future<int> insertListen({
    required TrackId trackId,
    required int playedAt,
    required int listenedMs,
    required String deviceId,
    PlayContext? context,
    required int now,
  }) async {
    final id = await _db.customInsert(
      'INSERT INTO play_log (uid, track_id, played_at, listened_ms, device_id, '
      'context_kind, context_ref, skipped, updated_at) '
      'VALUES (?, ?, ?, ?, ?, ?, ?, 0, ?)',
      variables: [
        Variable.withString(newUlid(nowMs: now)),
        Variable.withInt(trackId.value),
        Variable.withInt(playedAt),
        Variable.withInt(listenedMs),
        Variable.withString(deviceId),
        Variable<String>(context?.kind.name),
        Variable<String>(context?.ref),
        Variable.withInt(now),
      ],
    );
    _db.notifyUpdates({const TableUpdate('play_log')});
    return id;
  }

  /// Sets the listened time of the row [id].
  Future<void> updateListened(int id, int listenedMs, int now) async {
    await _db.customUpdate(
      'UPDATE play_log SET listened_ms = ?, updated_at = ? WHERE id = ?',
      variables: [
        Variable.withInt(listenedMs),
        Variable.withInt(now),
        Variable.withInt(id),
      ],
    );
    _db.notifyUpdates({const TableUpdate('play_log', kind: UpdateKind.update)});
  }

  /// Deletes the live rows whose `played_at` is in `[from, to)` (a missing side
  /// is open, none at all is the whole log) and returns how many went.
  /// `play_stats` is recomputed for the tracks touched, in the same
  /// transaction. Imported plays of the range that still wait for their song
  /// go too.
  Future<int> deleteRange({int? from, int? to}) {
    final where = ['deleted_at IS NULL'];
    final vars = <Variable>[];
    if (from != null) {
      where.add('played_at >= ?');
      vars.add(Variable.withInt(from));
    }
    if (to != null) {
      where.add('played_at < ?');
      vars.add(Variable.withInt(to));
    }
    const playedAt = "json_extract(payload, '\$.played_at')";
    final waiting = [
      "part = 'plays'",
      if (from != null) '$playedAt >= ?',
      if (to != null) '$playedAt < ?',
    ];
    return runPlayStatsBulk(_db, () async {
      final gone = undoBreak == 4
          ? 0
          : await _db.customUpdate(
              'DELETE FROM restore_pending WHERE ${waiting.join(' AND ')}',
              variables: vars,
            );
      if (gone > 0) _db.notifyUpdates({const TableUpdate('restore_pending')});
      return _db.customUpdate(
        'DELETE FROM play_log WHERE ${where.join(' AND ')}',
        variables: vars,
      );
    });
  }
}
