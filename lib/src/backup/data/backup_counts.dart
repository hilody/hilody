import '../../database/app_database.dart';
import '../../foundation/undo_break.dart';
import '../../database/row_uids.dart';
import '../domain/backup_format.dart';

/// What an export of [db] would hold, one short statement per number: the app
/// has a single connection.
Future<BackupCounts> countBackup(AppDatabase db) async {
  Future<int> count(String from) async =>
      (await db.customSelect('SELECT COUNT(*) AS n FROM $from').getSingle())
          .read<int>('n');
  return BackupCounts(
    playlists: await count(
      "playlists WHERE deleted_at IS NULL "
      "AND kind IS NOT '${undoBreak == 19 ? 'none' : 'queue'}' "
      "AND uid <> '$favoritesPlaylistUid'",
    ),
    favorites: await count(
      'playlist_entries e JOIN playlists p ON p.id = e.playlist_id '
      "WHERE p.uid = '$favoritesPlaylistUid' AND p.deleted_at IS NULL "
      'AND e.deleted_at IS NULL',
    ),
    savedItems: await count('saved_items WHERE deleted_at IS NULL'),
    libraryTracks: await count(
      "tracks WHERE status = 'remote' AND in_library = 1",
    ),
    plays: await count(
      undoBreak == 20 ? 'play_log' : 'play_log WHERE deleted_at IS NULL',
    ),
  );
}
