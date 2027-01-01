/// What reading a backup file hands to whoever imports it.
library;

import 'backup_format.dart';

/// Checked lines of one part.
class BackupBatch {
  const BackupBatch(this.part, this.json, this.rows);

  final BackupPart part;

  /// A JSON array of [rows] objects holding checked fields only, ready for
  /// `json_each`.
  final String json;
  final int rows;
}

/// What a file holds, from a reading of all of it.
class BackupSummary {
  const BackupSummary({
    required this.rows,
    required this.favorites,
    this.userPlaylists = 0,
    required this.dropped,
    required this.choices,
    required this.createdAt,
    required this.appVersion,
    this.editedSongs = 0,
    this.guideLines = const [],
  });

  /// Lines that passed, per part.
  final Map<BackupPart, int> rows;

  /// Entries of Favorites among [rows].
  final int favorites;

  /// The user's own playlists among [rows]: not Favorites, and of no other
  /// kind.
  final int userPlaylists;

  /// Lines left out: a field that breaks a rule, a parent that is not in the
  /// file, a setting that is not exported or too large, or a cover without its
  /// picture.
  final int dropped;

  /// The boxes the file was made with, those this app knows.
  final Set<BackupChoice> choices;

  /// Epoch ms; null when the manifest does not say.
  final int? createdAt;
  final String? appVersion;

  /// Songs with edited tags or lyrics.
  final int editedSongs;

  /// The checked `ai_guides` lines, see `BackupGuides`.
  final List<Map<String, Object?>> guideLines;
}

enum BackupImportStatus {
  /// Everything the file could give is on the device.
  done,

  /// Nothing was written: the device already holds what could be taken.
  nothingNew,

  /// The library part is in, some of the history is not: writing it failed, or
  /// a lost song was cleaned up before its plays came. Importing the same file
  /// again writes the rest.
  partial,

  /// Nothing was changed.
  failed,
}

/// Rows an import added or brought back.
class BackupImportCounts {
  const BackupImportCounts({
    this.sources = 0,
    this.songs = 0,
    this.libraryTracks = 0,
    this.playlists = 0,
    this.playlistEntries = 0,
    this.favorites = 0,
    this.savedItems = 0,
    this.savedItemTracks = 0,
    this.plays = 0,
    this.songSettings = 0,
    this.excludedFolders = 0,
    this.cloudFolders = 0,
  });

  final int sources;

  /// Songs the file created, not those already on the device.
  final int songs;
  final int libraryTracks;

  /// The user's own, not Favorites.
  final int playlists;

  /// Favorites included.
  final int playlistEntries;

  /// Favorites among [playlistEntries], so not added to [total] again.
  final int favorites;
  final int savedItems;
  final int savedItemTracks;
  final int plays;

  /// Changes to what is set per song: rating, lyrics offset, exclusion, tag
  /// edit, speed, lyrics and reading choices. One song may count several times.
  final int songSettings;
  final int excludedFolders;
  final int cloudFolders;

  int get total =>
      sources +
      songs +
      libraryTracks +
      playlists +
      playlistEntries +
      savedItems +
      savedItemTracks +
      plays +
      songSettings +
      excludedFolders +
      cloudFolders;
}

class BackupImportResult {
  const BackupImportResult(
    this.status, {
    this.counts = const BackupImportCounts(),
    this.unmatched = 0,
    this.invalid = 0,
    this.waiting = 0,
    this.error,
    this.ms = (library: 0, slowestPlays: 0, after: 0),
  });

  final BackupImportStatus status;
  final BackupImportCounts counts;

  /// Lines of the file (Library songs, playlist entries, saved items and
  /// their songs, plays) left out because their song or source is not on this
  /// device.
  final int unmatched;

  /// Lines left out because they do not fit: a source that is not what it
  /// says, a playlist of another kind, an entry of another playlist. What the
  /// reader already left out is `BackupSummary.dropped`.
  final int invalid;

  /// Lines of the file kept until their song or source is here.
  final int waiting;

  /// How long the import took, for the log: the library transaction, the
  /// slowest batch of the history, and all that came after the transaction.
  final ({int library, int slowestPlays, int after}) ms;

  /// What the reader said, for [BackupImportStatus.failed] and
  /// [BackupImportStatus.partial]; null when the database failed.
  final BackupException? error;
}
