import 'package:logging/logging.dart';

import '../../../database/database.dart';
import '../cloud/listing_runner.dart';
import '../history/history_writes.dart';
import '../membership/saved_item_writes.dart';
import '../playlists/playlist_entry_writes.dart';

final _log = Logger('library.scan.gc');

/// Runs the track GC and never throws: a failed GC must not fail a scan.
/// Returns how many tracks were deleted, null when the GC did not run (its
/// fail-closed checks refused, or the database failed).
Future<int?> runTrackGc(AppDatabase db, {required int now}) async {
  try {
    // Removals nobody committed or undid must not pin their tracks forever.
    await purgeRemovedPlaylistEntries(db, before: now - removedEntryGraceMs);
    await purgeUnsavedItems(db, before: now - removedEntryGraceMs);
    await purgeRemovedPlays(db, before: now - removedPlayGraceMs);
    await repairLegacyMissingPolicyExcluded(db, now: now);
    final deleted = await collectOrphanTracks(db, now: now);
    if (deleted > 0) _log.info('track GC deleted $deleted rows');
    return deleted;
  } on StateError catch (e) {
    // The helper refuses to run when a foreign key is not RESTRICT or
    // enforcement is off. Nothing was deleted.
    _log.warning('track GC refused to run: ${e.message}');
    return null;
  } on Object catch (e, st) {
    _log.severe('track GC failed', e, st);
    return null;
  }
}
