import 'package:drift/drift.dart';

import '../../../database/app_database.dart';
import '../../../library/domain/scan/album_grouping.dart';
import '../../../library/domain/scan/read_rules.dart';
import '../../../platform/domain/settings_store.dart';

/// What one run of the importer shares between its steps.
class ImportSession {
  ImportSession(
    this.db, {
    required this.settings,
    required this.readRules,
    required this.grouping,
    required this.androidStorage,
    required this.regroup,
    required this.revive,
    required this.now,
    this.takeCloudFolders = true,
  });

  final AppDatabase db;

  /// The settings of this device: what is off there stays off.
  final SettingsStore settings;
  final LibraryReadRules readRules;
  final AlbumGrouping grouping;
  final bool androidStorage;

  /// Groups the albums of these title keys again.
  final Future<void> Function(Set<String> titles) regroup;

  /// Whether a row the user removed comes back.
  final bool revive;

  /// Whether the cloud folders of a file are written or kept waiting.
  final bool takeCloudFolders;
  final int now;

  /// Albums the new songs belong to, regrouped once at the end.
  final albumTitles = <String>{};

  /// Albums of the songs whose tag edits were imported, regrouped once more
  /// after the commit.
  final editedTitles = <String>{};

  /// Whether there is an enabled music folder and every one was scanned to the
  /// end once, so that "the one song that looks like this" is not just the
  /// first one scanned.
  bool foldersScanned = false;

  int sources = 0;
  int songs = 0;
  int libraryTracks = 0;
  int playlists = 0;
  int playlistEntries = 0;
  int favorites = 0;
  int savedItems = 0;
  int savedItemTracks = 0;

  /// Rows written for what the user set per song, tag edits included.
  int songSettings = 0;
  int excludedFolders = 0;
  int cloudFolders = 0;
  int unmatched = 0;
  int invalid = 0;

  /// Lines of the user kept in `restore_pending`.
  int waiting = 0;

  Future<void> run(String sql, [List<Object?> args = const []]) =>
      db.customStatement(sql, args);

  /// Runs a write and answers how many rows it changed.
  Future<int> write(String sql, [List<Object?> args = const []]) =>
      db.customUpdate(sql, variables: variables(args));

  Future<List<QueryRow>> rows(String sql, [List<Object?> args = const []]) =>
      db.customSelect(sql, variables: variables(args)).get();

  Future<int> count(String sql, [List<Object?> args = const []]) async =>
      (await rows(sql, args)).single.read<int>('n');

  List<Variable> variables(List<Object?> args) => [
    for (final value in args) Variable(value),
  ];
}

/// A `FROM` source with one column per name of [fields], read from the lines
/// of the batch bound to its `?`, and `n`, the position of the line.
String lines(List<String> fields) =>
    '(SELECT key AS n, '
    '${fields.map((f) => "json_extract(value, '\$.$f') AS $f").join(', ')} '
    'FROM json_each(?))';

const _temporary = [
  'restore_source',
  'restore_tracks',
  'restore_map',
  'restore_claim',
  'restore_lost',
  'restore_batch',
  'restore_new',
  'restore_lists',
  'restore_fav',
  'restore_items',
  'restore_wait',
  'restore_due',
  'restore_accounts',
  'restore_created',
];

/// The TEMP tables of a run. They live in memory, so they hold what matching
/// needs and the tables of changed ids, never the file.
Future<void> createImportTables(ImportSession s) async {
  await dropImportTables(s);
  for (final sql in const [
    // Every source of the file; `source_id` stays NULL while it is not here.
    'CREATE TEMP TABLE restore_source (uid TEXT PRIMARY KEY, kind TEXT, '
        'source_id INTEGER, device_uid TEXT, removed INTEGER NOT NULL, '
        'enabled INTEGER NOT NULL)',
    // Songs of the music folders of this device.
    'CREATE TEMP TABLE restore_tracks (id INTEGER PRIMARY KEY, '
        'source_id INTEGER, lk TEXT, name TEXT, rel_path TEXT, '
        'size_bytes INTEGER, title TEXT, artist TEXT, album TEXT, '
        'duration_ms INTEGER, edited INTEGER, gone INTEGER)',
    'CREATE INDEX temp.restore_tracks_place ON restore_tracks (source_id, lk)',
    'CREATE INDEX temp.restore_tracks_file '
        'ON restore_tracks (name, size_bytes)',
    'CREATE INDEX temp.restore_tracks_title ON restore_tracks (title)',
    // Song uid of the file to the song of this device. `claimed`: found by its
    // file name or tags, so it may be a copy of that song.
    'CREATE TEMP TABLE restore_map (uid TEXT PRIMARY KEY, '
        'track_id INTEGER NOT NULL, claimed INTEGER NOT NULL DEFAULT 0)',
    // Songs found by file or tags, not handed out yet.
    'CREATE TEMP TABLE restore_claim (uid TEXT PRIMARY KEY, '
        'track_id INTEGER NOT NULL, score INTEGER NOT NULL)',
    // Songs of this device a waiting line lost to another.
    'CREATE TEMP TABLE restore_lost (uid TEXT, track_id INTEGER, '
        'PRIMARY KEY (uid, track_id))',
    // The song lines of one batch.
    'CREATE TEMP TABLE restore_batch (n INTEGER PRIMARY KEY, uid TEXT, '
        'source_uid TEXT, locator TEXT, rel_path TEXT, size_bytes INTEGER, '
        'duration_ms INTEGER, title TEXT, artist TEXT, album TEXT, '
        'edited INTEGER, line TEXT)',
    'CREATE TEMP TABLE restore_new (n INTEGER PRIMARY KEY, '
        'track_id INTEGER NOT NULL)',
    'CREATE TEMP TABLE restore_lists (uid TEXT PRIMARY KEY)',
    'CREATE TEMP TABLE restore_fav (track_id INTEGER PRIMARY KEY, uid TEXT)',
    'CREATE TEMP TABLE restore_items (uid TEXT PRIMARY KEY, id INTEGER)',
    // The lines of one batch that wait.
    'CREATE TEMP TABLE restore_wait (n INTEGER PRIMARY KEY, k TEXT, '
        'track TEXT, source TEXT, payload TEXT)',
    // The waiting plays a retry can write.
    'CREATE TEMP TABLE restore_due (id INTEGER PRIMARY KEY)',
    // Accounts of the file, and whether its folders are taken.
    'CREATE TEMP TABLE restore_accounts (source_id INTEGER PRIMARY KEY, '
        'take INTEGER NOT NULL)',
    // Songs this run created: their tags are those of the file.
    'CREATE TEMP TABLE restore_created (track_id INTEGER PRIMARY KEY)',
  ]) {
    await s.run(sql);
  }
}

Future<void> dropImportTables(ImportSession s) async {
  for (final table in _temporary) {
    await s.run('DROP TABLE IF EXISTS temp.$table');
  }
}
