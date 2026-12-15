import 'package:drift/drift.dart';

import 'library_source_tables.dart';

/// Values of `tracks.status`; a CHECK on the column enforces the set.
abstract final class TrackStatus {
  /// In the library. Set by the scanner only.
  static const present = 'present';

  /// File of a scanned source that was not seen in a complete scan.
  static const missing = 'missing';

  /// The user took it out of the library (source removed, mount disabled,
  /// folder excluded).
  static const hidden = 'hidden';

  /// Row of a reference-only (plugin) source; in the library only with
  /// `in_library = 1`.
  static const remote = 'remote';

  static const Set<String> values = {present, missing, hidden, remote};
}

/// One row per track of every source (local, remote, plugin). Foreign keys
/// into this table are always `ON DELETE RESTRICT`.
@DataClassName('Track')
@TableIndex(name: 'tracks_status', columns: {#status, #sourceId})
@TableIndex(name: 'tracks_added_at', columns: {#addedAt})
@TableIndex(
  name: 'tracks_album_key',
  columns: {#albumArtistKey, #albumTitleKey},
)
@TableIndex(name: 'tracks_album_base_title', columns: {#albumBaseTitleKey})
@TableIndex(name: 'tracks_language', columns: {#language})
@TableIndex.sql(
  'CREATE INDEX tracks_cover_version ON tracks (cover_scan_version) '
  "WHERE status = 'present'",
)
@TableIndex.sql(
  'CREATE INDEX tracks_name_key ON tracks (name_key) '
  "WHERE status = 'present'",
)
// Covers the visibility probe of the Genres list: one tiny b-tree answers
// "is this track visible" without reading the wide `tracks` row. The WHERE
// is the single literal term `lib = 1`: SQLite matches a partial index only
// against the exact term, and an index on a generated column is never used
// as covering.
@TableIndex.sql('CREATE INDEX tracks_visible ON tracks (id) WHERE lib = 1')
// Online songs the user put in the Library: lets reads that want local files
// only leave them out (`notOnlineLibraryWhere`) without reading wide rows.
@TableIndex.sql(
  'CREATE INDEX tracks_online_library ON tracks (id) '
  "WHERE status = 'remote' AND in_library = 1",
)
// Local rows the user took out of the library (Loại): lets the "excluded"
// page find them without scanning `tracks`. Nothing reads it yet.
@TableIndex.sql(
  'CREATE INDEX tracks_excluded ON tracks (excluded_at) '
  'WHERE excluded_at IS NOT NULL',
)
class Tracks extends Table {
  // Identity
  IntColumn get id => integer().autoIncrement()();
  TextColumn get uid => text().unique()();
  IntColumn get sourceId =>
      integer().references(Sources, #id, onDelete: KeyAction.restrict)();

  /// Path relative to the mount root, or the provider file id.
  TextColumn get locator => text()();

  // Snapshot (written by the scanner and the snapshot upsert)
  TextColumn get relPath => text()();
  TextColumn get revision => text().nullable()();
  IntColumn get mtimeMs => integer().nullable()();
  IntColumn get sizeBytes => integer().nullable()();
  IntColumn get startMs => integer().nullable()();
  IntColumn get endMs => integer().nullable()();
  TextColumn get songKey => text().nullable()();
  TextColumn get title => text()();
  TextColumn get titleSort => text().withDefault(const Constant(''))();

  /// Search form of the title, indexed by `track_search` (a TITLESORT tag
  /// changes `title_sort` but must not change what search finds).
  TextColumn get titleSearch => text().withDefault(const Constant(''))();
  TextColumn get artist => text().nullable()();
  TextColumn get album => text().nullable()();
  TextColumn get albumArtist => text().nullable()();
  TextColumn get genre => text().nullable()();
  TextColumn get composer => text().nullable()();
  TextColumn get language => text().nullable()();
  TextColumn get albumDisplayArtist => text().nullable()();
  TextColumn get artistSort => text().nullable()();
  TextColumn get albumSort => text().nullable()();
  TextColumn get artistSearch => text().nullable()();
  TextColumn get albumSearch => text().nullable()();
  TextColumn get albumArtistSearch => text().nullable()();
  TextColumn get genreSearch => text().nullable()();

  /// `searchForm(split composer names joined ' ')`, indexed by `track_search`.
  TextColumn get composerSearch => text().nullable()();

  /// True when `language` was detected from the text, not read from a tag.
  IntColumn get languageDetected => integer()
      .withDefault(const Constant(0))
      // A drift column check refers to its own column.
      // ignore: recursive_getters
      .check(languageDetected.isIn(const [0, 1]))();
  TextColumn get albumArtistKey => text().nullable()();
  TextColumn get albumTitleKey => text().nullable()();
  TextColumn get coverKey => text().nullable()();
  TextColumn get coverUrl => text().nullable()();

  /// The song page link of an online track (a plugin card's `webUrl`),
  /// stored under the same rule as `cover_url`; null for local rows.
  TextColumn get webUrl => text().nullable()();
  IntColumn get trackNo => integer().nullable()();
  IntColumn get trackTotal => integer().nullable()();
  IntColumn get discNo => integer().nullable()();
  IntColumn get discTotal => integer().nullable()();
  IntColumn get year => integer().nullable()();
  IntColumn get durationMs => integer().nullable()();
  IntColumn get bitrate => integer().nullable()();
  IntColumn get sampleRate => integer().nullable()();
  IntColumn get bitDepth => integer().nullable()();
  IntColumn get channels => integer().nullable()();

  /// Format the decoder reported (`FLAC`, `MP3`); NULL = derive it from the
  /// extension of `rel_path`.
  TextColumn get codec => text().nullable()();

  // Scan state (written by the scanner passes)
  /// Tag pass that produced the snapshot.
  IntColumn get tagsVersion => integer().withDefault(const Constant(0))();

  /// Version of the key, sort and search derivation.
  IntColumn get keysVersion => integer().withDefault(const Constant(0))();

  /// Cover pass version.
  IntColumn get coverScanVersion => integer().withDefault(const Constant(0))();

  /// Reserved for the lyrics module; 0 = no lyrics tokens.
  IntColumn get lyricsVersion => integer().withDefault(const Constant(0))();

  /// Error kind of the last failed tag pass; NULL = ok.
  TextColumn get scanError => text().nullable()();

  /// Error kind of the last failed cover pass; NULL = ok. Apart from
  /// `scan_error` so a cover timeout never reads as "tags unreadable".
  TextColumn get coverError => text().nullable()();

  // Duplicate hiding
  /// `groupKey` of the file name without folder and extension, written with
  /// the row by the scanner on every read; NULL = never merges, '' for an
  /// empty name.
  TextColumn get nameKey => text().nullable()();

  /// Written by `applyDuplicateHiding` only. 1 = another present copy with the same `name_key` is shown instead (the
  /// user switched on "merge tracks with the same file name"). Library views
  /// skip such rows; playlists and the queue still resolve them.
  IntColumn get dupHidden => integer()
      .withDefault(const Constant(0))
      // A drift column check refers to its own column.
      // ignore: recursive_getters
      .check(dupHidden.isIn(const [0, 1]))();

  // User (last write wins per field; survive every snapshot upsert)
  IntColumn get rating =>
      integer().nullable()
      // A drift column check refers to its own column.
      // ignore: recursive_getters
      .check(rating.isBetween(const Constant(0), const Constant(100)))();
  IntColumn get ratingUpdatedAt => integer().nullable()();
  IntColumn get lyricsOffsetMs => integer().withDefault(const Constant(0))();
  IntColumn get lyricsOffsetUpdatedAt => integer().nullable()();

  // Library membership
  /// Remote rows: 1 = the user put the song in the Library (♥ or a playlist
  /// of theirs). Never written by the snapshot upserts, so a rescan or a
  /// plugin refresh keeps it.
  IntColumn get inLibrary => integer()
      .withDefault(const Constant(0))
      // A drift column check refers to its own column.
      // ignore: recursive_getters
      .check(inLibrary.isIn(const [0, 1]))();

  /// Local rows: time the user excluded the file from the Library (Loại);
  /// NULL = not excluded. Kept apart from `status = 'hidden'` because the
  /// lifecycle restore would un-hide the row and the GC would collect it.
  IntColumn get excludedAt => integer().nullable()();

  /// Whether library views show the row. Kept by the triggers of
  /// `library_membership_triggers.drift`. Bulk writers that change `status`
  /// or `dup_hidden` set it in the same UPDATE (`libraryMembershipCore`), so
  /// the trigger finds it right; nothing else writes it. A plain
  /// column and not a generated one: SQLite never uses an index on a
  /// generated column as covering. Defaults to 1 so scanner inserts of
  /// `present` rows fire no correcting update.
  IntColumn get lib => integer()
      .withDefault(const Constant(1))
      // A drift column check refers to its own column.
      // ignore: recursive_getters
      .check(lib.isIn(const [0, 1]))();

  // Lifecycle
  TextColumn get status => text()
      .withDefault(const Constant(TrackStatus.present))
      // A drift column check refers to its own column.
      // ignore: recursive_getters
      .check(status.isIn(TrackStatus.values))();

  /// Set when a row becomes `missing`.
  IntColumn get missingSince => integer().nullable()();
  IntColumn get addedAt => integer()();
  IntColumn get updatedAt => integer()();

  // Extended release & album-identity columns. Appended at the end so `lib`
  // and `status` stay within SQLite's first 63 columns (required for partial
  // covering indexes `tracks_visible` and `tracks_online_library`).

  /// Compilation flag from file tags (`TCMP`, `cpil`, `COMPILATION`); NULL
  /// when absent or unrecognized.
  BoolColumn get compilation => boolean().nullable()();

  /// Normalized release type (`album`, `single`, `ep`, `compilation`, `live`,
  /// `soundtrack`, `remix`, `broadcast`, `other`); NULL when untagged.
  TextColumn get releaseType => text().nullable()();

  /// MusicBrainz release (album) identifier; NULL when untagged.
  TextColumn get mbAlbumId => text().nullable()();

  /// Base album keys written by the row builder, independent of library
  /// grouping rules and other tracks. `albumResolvePass` derives
  /// `album_artist_key` and `album_title_key` from these.
  TextColumn get albumBaseArtistKey => text().nullable()();
  TextColumn get albumBaseTitleKey => text().nullable()();

  @override
  List<Set<Column>> get uniqueKeys => [
    {sourceId, locator},
  ];

  @override
  List<String> get customConstraints => [
    // The GC never collects a `missing` row without `missing_since`.
    'CONSTRAINT tracks_missing_since CHECK '
        "(status <> 'missing' OR missing_since IS NOT NULL)",
  ];

  // Columns added after this point go at the end: SQLite tracks only the
  // first 63 columns one by one, and the partial indexes (`tracks_visible`,
  // `tracks_online_library`) stay covering only while `lib`, `status` and
  // `in_library` sit below that line.

  /// Compilation flag from file tags (`TCMP`, `cpil`, `COMPILATION`); NULL
  /// when absent or unrecognized.
  BoolColumn get compilation => boolean().nullable()();

  /// Normalized release type (`album`, `single`, `ep`, `compilation`, `live`,
  /// `soundtrack`, `remix`, `broadcast`, `other`); NULL when untagged.
  TextColumn get releaseType => text().nullable()();

  /// MusicBrainz release (album) identifier; NULL when untagged.
  TextColumn get mbAlbumId => text().nullable()();
}

/// Rarely read per-track data, split off the hot `tracks` rows. Owned
/// one-to-one child of `tracks`; the track GC deletes it first.
@DataClassName('TrackDetail')
class TrackDetails extends Table {
  IntColumn get trackId =>
      integer().references(Tracks, #id, onDelete: KeyAction.restrict)();
  TextColumn get comment => text().nullable()();

  /// JSON of tags without a column. Local rows: written by the scanner
  /// (`releaseDate`, `description`). Online rows: only `OnlineTrackWriter`
  /// writes it (`online` key: artist and album ids).
  TextColumn get extraTags => text().nullable()();

  /// Sidecar `.lrc` locator (path or file id).
  TextColumn get lrcLocator => text().nullable()();
  TextColumn get lrcRevision => text().nullable()();

  /// External cover image (locator or server image id).
  TextColumn get coverSrc => text().nullable()();

  @override
  Set<Column> get primaryKey => {trackId};
}

/// Artists of a track in tag order. Owned child of `tracks`; the scanner
/// rewrites a track's rows together with its snapshot.
@DataClassName('TrackArtist')
@TableIndex(name: 'track_artists_track', columns: {#trackId})
class TrackArtists extends Table {
  IntColumn get trackId =>
      integer().references(Tracks, #id, onDelete: KeyAction.restrict)();

  /// `groupKey(name)`.
  TextColumn get artistKey => text()();
  TextColumn get artistName => text()();

  /// Order of the artist in the tag, from 0.
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {artistKey, trackId};
}

/// Composers of a track in tag order. Same shape as [TrackArtists]; owned
/// child of `tracks`.
@DataClassName('TrackComposer')
@TableIndex(name: 'track_composers_track', columns: {#trackId})
class TrackComposers extends Table {
  IntColumn get trackId =>
      integer().references(Tracks, #id, onDelete: KeyAction.restrict)();

  /// `groupKey(composer_name)`.
  TextColumn get composerKey => text()();
  TextColumn get composerName => text()();

  /// Order of the composer in the tag, from 0.
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {composerKey, trackId};
}

/// Owners of the track's album (the artists whose pages list the album), in
/// tag order: the album-artist tag values split with the artist rules, else
/// the first track artist. Written only for tracks with an album key. Shape
/// of [TrackArtists]; membership only, album identity stays
/// `tracks.album_artist_key`. Owned child of `tracks`.
@DataClassName('TrackAlbumArtist')
@TableIndex(name: 'track_album_artists_track', columns: {#trackId})
class TrackAlbumArtists extends Table {
  IntColumn get trackId =>
      integer().references(Tracks, #id, onDelete: KeyAction.restrict)();

  /// `groupKey(artist_name)`.
  TextColumn get artistKey => text()();
  TextColumn get artistName => text()();

  /// Order of the owner in the tag, from 0.
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {artistKey, trackId};
}

/// Genres of a track in tag order, split on `;`. Same shape as
/// [TrackArtists]; owned child of `tracks`.
@DataClassName('TrackGenre')
@TableIndex(name: 'track_genres_track', columns: {#trackId})
class TrackGenres extends Table {
  IntColumn get trackId =>
      integer().references(Tracks, #id, onDelete: KeyAction.restrict)();

  /// `groupKey(genre_name)`.
  TextColumn get genreKey => text()();
  TextColumn get genreName => text()();

  /// Order of the genre in the tag, from 0.
  IntColumn get position => integer()();

  @override
  Set<Column> get primaryKey => {genreKey, trackId};

  /// The key-ordered primary key carries the name, so a group scan reads
  /// one b-tree and needs no row lookup.
  @override
  bool get withoutRowId => true;
}
