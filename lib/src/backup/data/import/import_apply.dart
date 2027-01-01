import 'package:hilody/src/foundation/undo_break.dart';

import '../../domain/backup_format.dart';
import 'import_edits.dart';
import 'import_library.dart';
import 'import_matching.dart';
import 'import_pending.dart';
import 'import_session.dart';
import 'import_songs.dart';
import 'import_sources.dart';
import 'import_tag_edits.dart';

/// Writes one batch of any part but the history, then keeps what waits. Parts
/// that are not imported are passed over. [ids] as in [settle].
Future<void> applyBatch(
  ImportSession s,
  BackupPart part,
  String batch, [
  List<int>? ids,
]) async {
  // Every song line is read by now: the parts after them use the matches.
  if (part != BackupPart.sources && part != BackupPart.tracks) {
    await resolveClaims(s);
  }
  switch (part) {
    case BackupPart.sources:
      await importSources(s, batch);
    case BackupPart.tracks:
      await loadSongLines(s, batch);
      await matchSongs(s);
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
    case BackupPart.trackUser:
      await importTrackUser(s, batch);
    case BackupPart.trackEdits:
      await importTrackEdits(s, batch);
    case BackupPart.songSpeeds:
      await importSongSpeeds(s, batch);
    case BackupPart.trackLyricsChoices:
      await importLyricsChoices(s, batch);
    case BackupPart.lyricsPins:
      await importLyricsPins(s, batch);
    case BackupPart.lyricsRejects:
      await importLyricsRejects(s, batch);
    case BackupPart.trackReadingPrefs:
      await importReadingPrefs(s, batch);
    case BackupPart.trackTranslationPrefs:
      await importTranslationPrefs(s, batch);
    case BackupPart.excludedFolders:
      await importExcludedFolders(s, batch);
    case BackupPart.cloudFolders:
      // Left out before `settle`, so nothing waits either.
      if (undoBreak != 25 && !s.takeCloudFolders) return;
      await importCloudFolders(s, batch);
    // Not imported.
    default:
      return;
  }
  await settle(s, part, batch, ids);
}
