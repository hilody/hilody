import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/isolate.dart' show DriftRemoteException;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:sqlite3/common.dart' show CommonDatabase, SqliteException;

import 'app_database.drift.dart';
import 'schema_guard.dart';
import 'tables.dart';

/// Settings every Hilody database connection needs. Extensions open on
/// `AppDatabase.openedConnection()`, never on an executor of their own. Pass it
/// as `NativeDatabase(setup:)` / `createInBackground(setup:)`; [AppDatabase]
/// repeats the per-connection pragmas (foreign keys, triggers, limits) when it
/// opens, but WAL itself comes only from here, so every production connection
/// must pass it.
///
/// Order matters: `busy_timeout` comes first because reading `user_version`
/// and switching to WAL may wait on a lock another process holds. `user_version`
/// is checked BEFORE any persistent pragma (`journal_mode = WAL`) so a database
/// from a newer Hilody build is refused before anything is written to the file.
/// WAL with `synchronous = NORMAL` makes a commit cost a log append instead of
/// two fsyncs. Trade-off: after a power loss or OS crash the last commits may be
/// lost (the file stays consistent); an app crash or kill loses nothing.
/// `journal_mode` is persistent in the file and reports `memory` for in-memory
/// databases. `journal_size_limit` shrinks the `-wal` file back to 8 MiB after
/// a big transaction.
void configureConnection(CommonDatabase db) {
  db.execute('PRAGMA busy_timeout = 5000');
  final versionRows = db.select('PRAGMA user_version');
  final userVersion = versionRows.isEmpty
      ? 0
      : (versionRows.first.values.first as int? ?? 0);
  if (userVersion > AppDatabase.currentSchemaVersion) {
    throw StateError(
      '$newerSchemaMessage '
      '(database is v$userVersion, this build supports up to '
      'v${AppDatabase.currentSchemaVersion})',
    );
  }
  final modeRows = db.select('PRAGMA journal_mode');
  final mode = modeRows.isEmpty
      ? ''
      : ((modeRows.first.values.first as String?) ?? '').toLowerCase();
  if (mode != 'wal' && mode != 'memory') {
    db.execute('PRAGMA journal_mode = WAL');
  }
  db
    ..execute('PRAGMA synchronous = NORMAL')
    ..execute('PRAGMA journal_size_limit = 8388608')
    ..execute('PRAGMA foreign_keys = ON')
    ..execute('PRAGMA recursive_triggers = ON');
}

/// The one database of the app. It owns `schemaVersion`; tables of extensions
/// live in their own drift databases opened on the same connection.
@DriftDatabase(
  tables: [
    ExtensionSchema,
    Sources,
    SourceMounts,
    ExcludedFolders,
    RemoteScanNodes,
    RemoteLibraryFolders,
    Tracks,
    TrackDetails,
    TrackArtists,
    TrackComposers,
    TrackAlbumArtists,
    TrackGenres,
    CoverColors,
    CustomCovers,
    PlayLog,
    PlayStats,
    TrackLyricsChoices,
    LyricsPins,
    LyricsRejects,
    OnlineLyrics,
    LyricsTranslations,
    TrackTranslationPrefs,
    QueueEntries,
    SongSpeeds,
    Playlists,
    PlaylistEntries,
    SavedItems,
    PluginRepos,
    Plugins,
    PluginData,
    Skins,
    AiConversations,
    AiMessages,
  ],
  include: {
    'tables/custom_cover_triggers.drift',
    'tables/library_membership_triggers.drift',
    'tables/library_track_search.drift',
    'tables/playback_stats.drift',
  },
)
class AppDatabase extends $AppDatabase {
  AppDatabase(QueryExecutor executor) : this._(executor, isReference: false);

  AppDatabase._(super.executor, {required bool isReference})
    : _isReferenceDatabase = isReference;

  /// Current schema version supported by this build; shared with
  /// [configureConnection] so newer databases are refused before persistent
  /// pragmas run.
  static const int currentSchemaVersion = 2;

  final bool _isReferenceDatabase;

  /// The rules as drift generated them; a test compares them with
  /// [streamUpdateRules].
  @visibleForTesting
  StreamQueryUpdateRules get generatedStreamUpdateRules =>
      super.streamUpdateRules;

  /// The generated rules minus "a write to `playlist_entries` updates
  /// `tracks`". drift derives that rule from the two membership triggers
  /// without reading their `WHEN`, so every heart of a local song, reorder,
  /// removal and saved-queue write would reload every `tracks` reader. The
  /// writers that really change a `tracks` row (an online song entering a
  /// user playlist) notify it themselves: `notifyLibraryEntry`. Computed once:
  /// drift reads this getter on every notification.
  @override
  late final StreamQueryUpdateRules streamUpdateRules = _withoutEntryRules();

  StreamQueryUpdateRules _withoutEntryRules() {
    const entryWrites = [
      TableUpdate('playlist_entries', kind: UpdateKind.insert),
      TableUpdate('playlist_entries', kind: UpdateKind.update),
    ];
    return StreamQueryUpdateRules([
      for (final rule in generatedStreamUpdateRules.rules)
        if (!(rule is WritePropagation &&
            rule.result.isNotEmpty &&
            rule.result.every((u) => u.table == 'tracks') &&
            entryWrites.any(rule.on.matches)))
          rule,
    ]);
  }

  /// Opens (or creates) the database file on a background isolate, so queries
  /// and scanner writes never block UI frames. [configureConnection] runs
  /// inside that isolate and must stay a top-level function. `beforeOpen` (and
  /// the schema guard in it) runs on the calling isolate; its errors and
  /// SQLite's reach callers as `DriftRemoteException` (nested for `beforeOpen`).
  /// For a SQLite error `remoteCause` is the `SqliteException` (one level);
  /// for `beforeOpen` errors rely only on `toString()`.
  ///
  /// Keep it a single connection (no `readPool`): TEMP tables and triggers
  /// (play stats bulk, track GC), pragmas and transactions are per connection.
  factory AppDatabase.file(File file) => AppDatabase(
    NativeDatabase.createInBackground(file, setup: configureConnection),
  );

  /// Opens this database (migration, schema guard) and returns the connection
  /// extension databases open on (`ProDatabase.connect(await db.openedConnection())`).
  /// Always use this for extensions: the remote executor runs the migration of
  /// the last database that touched it, so an extension that queried first
  /// would run its own create step against the file.
  Future<DatabaseConnection> openedConnection() async {
    await doWhenOpened((_) async {});
    return connection;
  }

  /// The raw connection (drift marks `connection` protected). Only valid after
  /// the database opened; prefer [openedConnection].
  DatabaseConnection get sharedConnection => connection;

  /// Copies the pages of the `-wal` log into `hilody.db`
  /// (`PRAGMA wal_checkpoint(PASSIVE)`: SQLite never blocks readers or writers
  /// for it). On the single drift connection the call queues behind any
  /// transaction in progress, so `busy` cannot happen today. SQLite only does it
  /// by itself at 1000 pages, and the app is usually killed rather than
  /// closed, so without this the main file stays tiny while every change sits
  /// in the log. Runs on the database isolate through the existing
  /// connection, so it never blocks the UI isolate. Returns null when the
  /// database is not in WAL mode (in memory): nothing to do.
  Future<WalCheckpoint?> checkpointWal() async {
    final mode = await customSelect('PRAGMA journal_mode').getSingle();
    if (mode.read<String>('journal_mode').toLowerCase() != 'wal') return null;
    final row = await customSelect('PRAGMA wal_checkpoint(PASSIVE)')
        .getSingle();
    return WalCheckpoint(
      busy: row.read<int>('busy') != 0,
      logFrames: row.read<int>('log'),
      checkpointedFrames: row.read<int>('checkpointed'),
    );
  }

  /// Verifies this database file's schema against a fresh reference database.
  /// Called automatically by the schema guard when no migration ran, and
  /// explicitly by migration tests right after each migration step.
  @visibleForTesting
  Future<void> verifySchemaMatchesReference() =>
      verifyDevSchema(this, openReference: _ReferenceAppDatabase.new);

  static String _indexIfNotExistsSql(String createSql) {
    final normalized = createSql.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (RegExp(
      r'^CREATE\s+(?:UNIQUE\s+)?INDEX\s+IF\s+NOT\s+EXISTS\b',
      caseSensitive: false,
    ).hasMatch(normalized)) {
      return normalized;
    }
    return normalized.replaceFirstMapped(
      RegExp(r'^(CREATE\s+(?:UNIQUE\s+)?INDEX)\s+', caseSensitive: false),
      (m) => '${m[1]} IF NOT EXISTS ',
    );
  }

  static bool _isSqliteBusy(Object error) {
    Object? current = error;
    for (var i = 0; i < 4 && current != null; i++) {
      if (current is SqliteException && current.resultCode == 5) return true;
      if (current is DriftRemoteException) {
        current = current.remoteCause;
      } else {
        break;
      }
    }
    return false;
  }

  /// Retries transient `SQLITE_BUSY` (code 5) errors during concurrent DDL
  /// migration when two connections open and upgrade the same file together.
  /// Never retries schema errors (`SQLITE_ERROR`), shape mismatches, or other
  /// failures.
  static Future<T> _retryOnBusy<T>(Future<T> Function() action) async {
    const maxAttempts = 6;
    for (var attempt = 0; ; attempt++) {
      try {
        return await action();
      } on Object catch (error) {
        if (!_isSqliteBusy(error) || attempt + 1 >= maxAttempts) rethrow;
        await Future<void>.delayed(Duration(milliseconds: 20 << attempt));
      }
    }
  }

  /// Atomically creates [name] with `IF NOT EXISTS` and verifies the resulting
  /// `sqlite_master` SQL matches [createSql]. Safe across concurrent upgrades.
  Future<void> _ensureIndex(String name, String createSql) async {
    final expectedSql = createSql.replaceAll(RegExp(r'\s+'), ' ').trim();
    await _retryOnBusy(
      () => customStatement(_indexIfNotExistsSql(expectedSql)),
    );
    final existing = await customSelect(
      "SELECT sql FROM sqlite_master WHERE type = 'index' AND name = ?",
      variables: [Variable.withString(name)],
    ).getSingleOrNull();
    final actualSql = existing
        ?.read<String?>('sql')
        ?.replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    if (actualSql != expectedSql) {
      throw StateError(
        '$incompatibleMigrationBaselineMessage: '
        'index $name does not match expected shape',
      );
    }
  }

  @override
  int get schemaVersion => currentSchemaVersion;

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (m) => m.createAll(),
    onUpgrade: (m, from, to) async {
      if (from > to) {
        throw StateError(
          '$newerSchemaMessage '
          '(database is v$from, this build supports up to v$to)',
        );
      }
      if (from < 2) {
        final missingIndexes = await preflightV1Baseline(
          this,
          openReference: _ReferenceAppDatabase.new,
        );
        for (final index in missingIndexes) {
          await _ensureIndex(index.name, index.sql);
        }
        await _retryOnBusy(() => m.createTable(skins));
        await _ensureIndex(
          skinsRepoEntry.entityName,
          skinsRepoEntry.createStatementsByDialect[SqlDialect.sqlite]!,
        );
      }
    },
    beforeOpen: (details) async {
      // `journal_mode` is a property of the file, set once by
      // [configureConnection]; only per-connection pragmas repeat here.
      await customStatement('PRAGMA busy_timeout = 5000');
      await customStatement('PRAGMA synchronous = NORMAL');
      await customStatement('PRAGMA journal_size_limit = 8388608');
      await customStatement('PRAGMA foreign_keys = ON');
      await customStatement('PRAGMA recursive_triggers = ON');
      // Schema guard: runs only on opens where no migration ran (same-version
      // reopen), so a completed migration never triggers old-schema recovery.
      // Migration tests assert verifySchemaMatchesReference() explicitly.
      if (!_isReferenceDatabase &&
          details.versionBefore == details.versionNow) {
        await verifyDevSchema(this, openReference: _ReferenceAppDatabase.new);
      }
      // No transaction is in flight at open, so a set switch is stale
      // (left by a crash) and would freeze the stats triggers.
      await customStatement(
        'UPDATE play_stats_ctl SET bulk = 0 WHERE bulk <> 0',
      );
    },
  );
}

/// Result of [AppDatabase.checkpointWal]: [logFrames] pages are in the log,
/// [checkpointedFrames] of them are now in the main file. [busy] is true when
/// a reader or writer kept the checkpoint from finishing; the rest is done on
/// the next one.
class WalCheckpoint {
  const WalCheckpoint({
    required this.busy,
    required this.logFrames,
    required this.checkpointedFrames,
  });

  final bool busy;
  final int logFrames;
  final int checkpointedFrames;
}

/// The fresh in-memory copy the schema guard compares a file against. It is
/// its own type so drift does not warn about two `AppDatabase`s, and it never
/// runs the guard itself, so it cannot recurse.
class _ReferenceAppDatabase extends AppDatabase {
  _ReferenceAppDatabase()
    : super._(
        NativeDatabase.memory(setup: configureConnection),
        isReference: true,
      );
}
