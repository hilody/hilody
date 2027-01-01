import '../../../foundation/undo_break.dart';
import '../../domain/backup_format.dart';
import 'import_library.dart';
import 'import_matching.dart';
import 'import_pending.dart';
import 'import_session.dart';
import 'import_songs.dart';
import 'import_sources.dart';

/// Writes one batch of any part but the history, then keeps what waits. Parts
/// that are not imported are passed over. [ids] as in [settle].
Future<void> applyBatch(
  ImportSession s,
  BackupPart part,
  String batch, [
  List<int>? ids,
]) async {
  // Every song line is read by now: the parts after them use the matches.
  if (undoBreak != 44 &&
      part != BackupPart.sources &&
      part != BackupPart.tracks) {
    await resolveClaims(s);
  }
  switch (part) {
    case BackupPart.sources:
      await importSources(s, batch);
    case BackupPart.tracks:
      await loadSongLines(s, batch);
      await matchSongs(s);
      if (undoBreak == 46) await resolveClaims(s);
      await createSongs(s);
    case BackupPart.libraryTracks:
      await importLibraryTracks(s, batch);
    case BackupPart.playlists:
      await importPlaylists(s, batch);
    case BackupPart.playlistEntries:
      await importPlaylistEntries(s, batch);
    case BackupPart.savedItems:
      await importSavedItems(s, batch);
    case BackupPart.savedItemTracks:
      await importSavedItemTracks(s, batch);
    // Not imported.
    default:
      return;
  }
  await settle(s, part, batch, ids);
}
