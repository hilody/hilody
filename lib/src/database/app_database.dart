import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:sqlite3/common.dart'
    show CommonDatabase, SqlError, SqlExtendedError;

import 'app_database.drift.dart';
import 'schema_guard.dart';
import 'seekbar_plugin_cleanup.dart';
import 'sqlite_errors.dart';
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
/// For older pre-migration databases (`0 < user_version < currentSchemaVersion`),
/// switching to WAL is deferred until migration compatibility and DDL commit
/// succeed so refused files are never written.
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
  if (userVersion == 0 || userVersion == AppDatabase.currentSchemaVersion) {
    final modeRows = db.select('PRAGMA journal_mode');
    final mode = modeRows.isEmpty
        ? ''
        : ((modeRows.first.values.first as String?) ?? '').toLowerCase();
    if (mode != 'wal' && mode != 'memory') {
      db.execute('PRAGMA journal_mode = WAL');
    }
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
    TrackEdits,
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
    LyricsReadings,
    TrackReadingPrefs,
    LyricsTranslations,
    TrackTranslationPrefs,
    QueueEntries,
    SongSpeeds,
    Playlists,
    PlaylistEntries,
    SavedItems,
    SavedItemTracks,
    PluginRepos,
    Plugins,
    PluginData,
    Skins,
    AiConversations,
    AiMessages,
    AiSkills,
    AiStoreSkills,
    RestorePending,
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
  static const int currentSchemaVersion = 11;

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

  static bool _isUniqueConstraintError(Object error) {
    final sqliteError = unwrapSqliteException(error);
    if (sqliteError == null) return false;
    return sqliteError.extendedResultCode ==
            SqlExtendedError.SQLITE_CONSTRAINT_UNIQUE ||
        sqliteError.resultCode == SqlError.SQLITE_CONSTRAINT;
  }

  /// Returns true when `sqlite_master` already holds [type] + [name] matching
  /// [expected] (owner table and normalized SQL).
  Future<bool> _matchesSchemaObject(
    String type,
    String name,
    SchemaObject expected,
  ) async {
    final existing = await customSelect(
      'SELECT tbl_name, sql FROM sqlite_master WHERE type = ? AND name = ?',
      variables: [Variable.withString(type), Variable.withString(name)],
    ).getSingleOrNull();
    final actualTable = existing?.read<String?>('tbl_name');
    final actualSql = existing
        ?.read<String?>('sql')
        ?.replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return actualTable == expected.table && actualSql == expected.sql;
  }

  /// Verifies that `sqlite_master` holds the expected [type] + [name] object
  /// with both matching owner table (`tbl_name`) and normalized SQL.
  Future<void> _verifySchemaObject(
    String type,
    String name,
    SchemaObject expected,
  ) async {
    if (!await _matchesSchemaObject(type, name, expected)) {
      throw StateError(
        '$incompatibleMigrationBaselineMessage: '
        '$type $name does not match expected shape',
      );
    }
  }

  /// Atomically creates [name] with `IF NOT EXISTS`, classifies uniqueness
  /// conflicts as an incompatible baseline (keeping transient I/O and busy
  /// errors distinct), and verifies both owner table and SQL in
  /// `sqlite_master`.
  Future<void> _ensureIndex(String name, SchemaObject expected) async {
    try {
      await customStatement(_indexIfNotExistsSql(expected.sql));
    } on Object catch (error) {
      if (_isUniqueConstraintError(error)) {
        throw StateError(
          '$incompatibleMigrationBaselineMessage: '
          'index $name failed uniqueness constraint',
        );
      }
      rethrow;
    }
    await _verifySchemaObject('index', name, expected);
  }

  Future<void> _ensureWalMode() async {
    final row = await customSelect('PRAGMA journal_mode').getSingleOrNull();
    final mode = (row?.read<String?>('journal_mode') ?? '').toLowerCase();
    if (mode != 'wal' && mode != 'memory') {
      await customStatement('PRAGMA journal_mode = WAL');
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
      if (from < currentSchemaVersion) {
        final referenceSchema = await loadReferenceSchema(
          _ReferenceAppDatabase.new,
        );
        // Fast read-only preflight before taking a write lock or changing
        // persistent database settings.
        await preflightBaseline(
          this,
          from: from,
          to: to,
          openReference: _ReferenceAppDatabase.new,
          expectedSchema: referenceSchema,
        );
        // Recheck under write serialization (BEGIN IMMEDIATE) and run all
        // additive repairs, DDL, data cleanup and verification in one
        // rollback-capable transaction so any failure leaves the older file
        // unchanged.
        final removedSeekbarPlugins = <RemovedSeekbarPlugin>[];
        await transaction(() async {
          final plan = await preflightBaseline(
            this,
            from: from,
            to: to,
            openReference: _ReferenceAppDatabase.new,
            expectedSchema: referenceSchema,
          );
          for (final index in plan.missingIndexes) {
            await _ensureIndex(index.name, index.expected);
          }
          if (from < 2) {
            await m.createTable(skins);
            await _verifySchemaObject(
              'table',
              'skins',
              plan.expectedObjects['table:skins']!,
            );
            await _ensureIndex(
              skinsRepoEntry.entityName,
              plan.expectedObjects['index:skins_repo_entry']!,
            );
          }
          if (from < 3) {
            await m.createTable(savedItemTracks);
            await _verifySchemaObject(
              'table',
              'saved_item_tracks',
              plan.expectedObjects['table:saved_item_tracks']!,
            );
            await _ensureIndex(
              savedItemTracksTrack.entityName,
              plan.expectedObjects['index:saved_item_tracks_track']!,
            );
          }
          if (from < 4) {
            final rows = await customSelect(
              "SELECT install_id, package_dir FROM plugins "
              "WHERE kind = 'seekbar'",
            ).get();
            for (final row in rows) {
              removedSeekbarPlugins.add((
                installId: row.read<String>('install_id'),
                packageDir: row.read<String?>('package_dir'),
              ));
            }
            if (removedSeekbarPlugins.isNotEmpty) {
              await customStatement(
                "DELETE FROM plugin_data WHERE install_id IN "
                "(SELECT install_id FROM plugins WHERE kind = 'seekbar')",
              );
              await customStatement(
                "DELETE FROM plugins WHERE kind = 'seekbar'",
              );
            }
          }
          if (from < 5) {
            await m.createTable(lyricsReadings);
            await _verifySchemaObject(
              'table',
              'lyrics_readings',
              plan.expectedObjects['table:lyrics_readings']!,
            );
            await _ensureIndex(
              lyricsReadingsLookup.entityName,
              plan.expectedObjects['index:lyrics_readings_lookup']!,
            );
            await m.createTable(trackReadingPrefs);
            await _verifySchemaObject(
              'table',
              'track_reading_prefs',
              plan.expectedObjects['table:track_reading_prefs']!,
            );
            final expectedPins = plan.expectedObjects['table:lyrics_pins']!;
            if (!await _matchesSchemaObject(
              'table',
              'lyrics_pins',
              expectedPins,
            )) {
              await customStatement('DROP TABLE IF EXISTS "lyrics_pins"');
              await m.createTable(lyricsPins);
              await _verifySchemaObject('table', 'lyrics_pins', expectedPins);
            }
            final expectedOnline = plan.expectedObjects['table:online_lyrics']!;
            if (!await _matchesSchemaObject(
              'table',
              'online_lyrics',
              expectedOnline,
            )) {
              await customStatement('DROP TABLE IF EXISTS "online_lyrics"');
              await m.createTable(onlineLyrics);
              await _verifySchemaObject(
                'table',
                'online_lyrics',
                expectedOnline,
              );
            }
          }
          if (from < 6) {
            await m.createTable(trackEdits);
            await _verifySchemaObject(
              'table',
              'track_edits',
              plan.expectedObjects['table:track_edits']!,
            );
          }
          // Before v5 the step above already made both tables in this shape.
          if (from >= 5 && from < 7) {
            // A cache: dropped and made again.
            await customStatement('DROP TABLE IF EXISTS "lyrics_readings"');
            await m.createTable(lyricsReadings);
            await _verifySchemaObject(
              'table',
              'lyrics_readings',
              plan.expectedObjects['table:lyrics_readings']!,
            );
            await _ensureIndex(
              lyricsReadingsLookup.entityName,
              plan.expectedObjects['index:lyrics_readings_lookup']!,
            );
            // The user's choices are kept: losing "on device only" would let
            // the song's lyrics be sent later.
            final expected = plan.expectedObjects['table:track_reading_prefs']!;
            if (!await _matchesSchemaObject(
              'table',
              'track_reading_prefs',
              expected,
            )) {
              await m.addColumn(trackReadingPrefs, trackReadingPrefs.aiPlugin);
              await m.addColumn(
                trackReadingPrefs,
                trackReadingPrefs.aiPluginInstalledAt,
              );
              await _verifySchemaObject(
                'table',
                'track_reading_prefs',
                expected,
              );
            }
          }
          if (from < 8) {
            await m.createTable(aiSkills);
            await _verifySchemaObject(
              'table',
              'ai_skills',
              plan.expectedObjects['table:ai_skills']!,
            );
          }
          if (from < 9) {
            await m.createTable(aiStoreSkills);
            await _verifySchemaObject(
              'table',
              'ai_store_skills',
              plan.expectedObjects['table:ai_store_skills']!,
            );
            // Catalogs stored by an older build have no skills in them: read
            // again.
            await customStatement(
              'UPDATE plugin_repos SET refreshed_at = NULL',
            );
          }
          if (from < 10) {
            await m.createTable(restorePending);
            await _verifySchemaObject(
              'table',
              'restore_pending',
              plan.expectedObjects['table:restore_pending']!,
            );
            for (final index in [restorePendingKey, restorePendingTrack]) {
              await _ensureIndex(
                index.entityName,
                plan.expectedObjects['index:${index.entityName}']!,
              );
            }
          }
          if (from < 11 && undoForCheck != 3) {
            final expected = plan.expectedObjects['table:plugins']!;
            // Dropped in place: rebuilding the table would delete its rows,
            // which `plugin_data` refers to with ON DELETE RESTRICT.
            if (undoForCheck == 1) {
              await customStatement('DROP TABLE "plugins"');
              await m.createTable(plugins);
            } else if (undoForCheck == 5 ||
                !await _matchesSchemaObject('table', 'plugins', expected)) {
              if (undoForCheck == 4) {
                await customStatement('DELETE FROM plugin_data');
              }
              await customStatement(
                'ALTER TABLE "plugins" DROP COLUMN "consented_hosts_json"',
              );
              await _verifySchemaObject('table', 'plugins', expected);
            }
          }
        });
        if (undoForCheck == 3 && from < 11) {
          final expected = referenceSchema['table:plugins']!;
          if (!await _matchesSchemaObject('table', 'plugins', expected)) {
            await customStatement(
              'ALTER TABLE "plugins" DROP COLUMN "consented_hosts_json"',
            );
          }
        }
        await _ensureWalMode();
        if (removedSeekbarPlugins.isNotEmpty) {
          await cleanUpRemovedSeekbarPluginDirs(
            () => databaseFilePath(this),
            removedSeekbarPlugins,
          );
        }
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
