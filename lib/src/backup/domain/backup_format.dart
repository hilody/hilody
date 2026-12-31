/// The backup file: a ZIP with `manifest.json` and one folder of NDJSON chunks
/// per part (`plays/0001.ndjson`, `plays/0002.ndjson`, …), and the chosen cover
/// images as `covers/<cover_key>.jpg`. See `docs/backup.md`.
library;

const backupFormatName = 'hilody-backup';

/// Raised only when an older app would read a newer file wrongly. A new part or
/// field does not raise it: readers skip what they do not know.
const backupFormatVersion = 1;

const backupManifestName = 'manifest.json';

/// Where the image of a `custom_covers` line is. [coverKey] must have passed
/// the cover key check: it is part of the name.
String backupCoverName(String coverKey) => 'covers/$coverKey.jpg';

/// The boxes the user can pick when exporting.
enum BackupChoice {
  /// Playlists, Favorites, online songs added to the Library, saved albums and
  /// playlists.
  playlists,

  /// Listening history.
  history,

  /// What the user changed about songs, albums and artists: tags, lyrics,
  /// chosen covers, excluded songs and the other choices kept per song.
  edits,

  /// App settings, the chosen cloud folders, AI instructions and own skills,
  /// and the lists of installed plugins, skins, skills, repositories and
  /// accounts. No plugin settings, no password.
  settings,
}

/// A part of the file. The order of the values is the order they are written:
/// a parent before its children, then the songs and sources the other parts
/// named.
enum BackupPart {
  playlists('playlists', choice: BackupChoice.playlists),
  playlistEntries('playlist_entries', choice: BackupChoice.playlists),
  libraryTracks('library_tracks', choice: BackupChoice.playlists),
  savedItems('saved_items', choice: BackupChoice.playlists),
  savedItemTracks('saved_item_tracks', choice: BackupChoice.playlists),
  plays('plays', choice: BackupChoice.history),
  trackUser('track_user', choice: BackupChoice.edits),
  trackEdits('track_edits', choice: BackupChoice.edits),
  songSpeeds('song_speeds', choice: BackupChoice.edits),
  trackLyricsChoices('track_lyrics_choices', choice: BackupChoice.edits),
  lyricsPins('lyrics_pins', choice: BackupChoice.edits),
  lyricsRejects('lyrics_rejects', choice: BackupChoice.edits),
  trackReadingPrefs('track_reading_prefs', choice: BackupChoice.edits),
  trackTranslationPrefs('track_translation_prefs', choice: BackupChoice.edits),
  excludedFolders('excluded_folders', choice: BackupChoice.edits),
  customCovers('custom_covers', choice: BackupChoice.edits),
  cloudFolders('cloud_folders', choice: BackupChoice.settings),
  settings('settings', choice: BackupChoice.settings),
  aiGuides('ai_guides', choice: BackupChoice.settings),
  installed('installed', choice: BackupChoice.settings),
  tracks('tracks'),
  sources('sources');

  const BackupPart(this.folder, {this.choice});

  /// Folder of the part in the ZIP, and its name in the manifest.
  final String folder;

  /// The box that brings the part; null for `tracks` and `sources`, which go
  /// with whatever names them.
  final BackupChoice? choice;
}

/// What a limit counts.
enum BackupLimit { fileBytes, totalBytes, entryBytes, entries, rows }

/// Sizes a backup file may not pass. The writer checks the same numbers a
/// reader does, so the app never makes a file it would refuse.
class BackupLimits {
  const BackupLimits({
    this.fileBytes = 512 * _mib,
    this.totalBytes = 2048 * _mib,
    this.entryBytes = 8 * _mib,
    this.entries = 20000,
    this.rows = 5000000,
    this.lineBytes = 4 * _mib,
    this.chunkBytes = 4 * _mib,
  });

  static const _mib = 1024 * 1024;

  /// The ZIP file itself.
  final int fileBytes;

  /// All entries, unpacked.
  final int totalBytes;

  /// One entry, unpacked.
  final int entryBytes;
  final int entries;

  /// NDJSON lines of all parts.
  final int rows;

  /// A longer line is left out and counted.
  final int lineBytes;

  /// A chunk closes once it is larger than this.
  final int chunkBytes;
}

sealed class BackupException implements Exception {
  const BackupException();
}

final class BackupTooLarge extends BackupException {
  const BackupTooLarge(this.limit);
  final BackupLimit limit;

  @override
  String toString() => 'BackupTooLarge: ${limit.name}';
}

/// The file could not be written (no space, no permission, …).
final class BackupWriteFailed extends BackupException {
  const BackupWriteFailed(this.detail, {this.noSpace = false});

  /// For the log only: it may hold paths.
  final String detail;

  /// The storage is full.
  final bool noSpace;

  @override
  String toString() => 'BackupWriteFailed: $detail';
}

/// The caller asked the export to stop.
final class BackupCancelled extends BackupException {
  const BackupCancelled();
}

/// How much there is to export.
class BackupCounts {
  const BackupCounts({
    required this.playlists,
    required this.favorites,
    required this.savedItems,
    required this.libraryTracks,
    required this.plays,
  });

  /// Without Favorites and the saved queue.
  final int playlists;
  final int favorites;

  /// Saved online albums and playlists.
  final int savedItems;

  /// Online songs added to the Library.
  final int libraryTracks;
  final int plays;
}

/// What an export wrote.
class BackupResult {
  const BackupResult({required this.counts, required this.dropped});

  /// Lines per part folder; a picked part with nothing in it counts 0.
  final Map<String, int> counts;

  /// Lines left out: longer than [BackupLimits.lineBytes], holding a number
  /// JSON cannot write, or a chosen cover whose image could not be taken.
  final int dropped;
}
