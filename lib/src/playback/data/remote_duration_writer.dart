import 'package:drift/drift.dart';

import '../../media/domain/track_id.dart';
import '../domain/remote_duration_store.dart';

/// Longest length taken as a real track; anything above is a broken or
/// endless stream. Mirrors `maxPluginDurationMs` of the online card contract
/// (`online/domain/contract/contract_limits.dart`), which playback cannot
/// import.
const maxStoredDurationMs = 24 * 60 * 60 * 1000;

/// Writes the measured length of a remote track once, so lists show a time
/// for rows a plugin gave no duration for.
class RemoteDurationWriter implements RemoteDurationStore {
  RemoteDurationWriter(this._db);

  final DatabaseConnectionUser _db;

  @override
  Future<void> storeIfMissing(TrackId id, int durationMs) async {
    if (durationMs <= 0 || durationMs > maxStoredDurationMs) return;
    // Only a remote row without a duration: a local row's length comes from
    // its tags and a known length is never replaced.
    final changed = await _db.customUpdate(
      "UPDATE tracks SET duration_ms = ? WHERE id = ? "
      "AND status = 'remote' AND duration_ms IS NULL",
      variables: [Variable.withInt(durationMs), Variable.withInt(id.value)],
    );
    // Lists watch the table: they refresh through their normal streams.
    if (changed > 0) {
      _db.notifyUpdates({const TableUpdate('tracks', kind: UpdateKind.update)});
    }
  }
}
