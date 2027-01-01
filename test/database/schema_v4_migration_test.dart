import 'dart:io';

import 'package:drift/drift.dart'
    show
        ApplyInterceptor,
        MigrationStrategy,
        OpeningDetails,
        QueryExecutor,
        QueryExecutorUser,
        QueryInterceptor,
        driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/old_database_file.dart';
import 'package:hilody/src/database/schema_guard.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import 'support/test_db.dart';

const _seekbarId1 = 'plugin-11111111111111111111111111111111';
const _seekbarId2 = 'plugin-22222222222222222222222222222222';
const _seekbarSymlinkId = 'plugin-33333333333333333333333333333333';
const _lyricsId = 'plugin-aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
const _streamingId = 'plugin-bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb';

void main() {
  group('schema v4 migration', () {
    late Directory dir;
    late File file;

    setUp(() {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      dir = Directory.systemTemp.createTempSync('hilody_mig_v4_');
      file = File('${dir.path}/hilody.db');
    });
    tearDown(() => dir.deleteSync(recursive: true));

    void insertPlugin(
      sqlite.Database raw, {
      required String installId,
      required String kind,
      required String name,
      String? packageDir = 'v1-1000',
      int? removedAt,
      bool withData = false,
    }) {
      raw.execute(
        'INSERT INTO plugins ('
        'install_id, kind, name, version, api_version, manifest_json, '
        'package_dir, package_sha256, origin, origin_label, '
        'consented_hosts_json, installed_at, updated_at, removed_at'
        ') VALUES (?, ?, ?, 1, 1, ?, ?, ?, ?, ?, ?, 100, 100, ?)',
        [
          installId,
          kind,
          name,
          '{}',
          packageDir,
          'a' * 64,
          'file',
          '$name.zip',
          '[]',
          removedAt,
        ],
      );
      if (withData) {
        raw.execute(
          'INSERT INTO plugin_data (install_id, config_json) VALUES (?, ?)',
          [installId, '{"k":"v"}'],
        );
      }
    }

    Directory createPluginPackageDir(String installId, String packageDir) {
      final d = Directory('${dir.path}/plugins/$installId/$packageDir')
        ..createSync(recursive: true);
      File('${d.path}/plugin.json').writeAsStringSync('{}');
      return d;
    }

    void seedFrozenVersion(
      File target,
      int version, {
      void Function(sqlite.Database)? mutate,
      bool deleteMode = false,
    }) {
      final schemaSql = File('test/database/fixtures/schema_v$version.sql')
          .readAsStringSync();
      final raw = sqlite.sqlite3.open(target.path);
      try {
        if (!deleteMode) configureConnection(raw);
        raw.execute(schemaSql);
        mutate?.call(raw);
        if (deleteMode) {
          raw.execute('PRAGMA journal_mode = DELETE');
        }
      } finally {
        raw.close();
      }
    }

    void seedFrozenV3(
      File target, {
      void Function(sqlite.Database)? mutate,
      bool deleteMode = false,
    }) => seedFrozenVersion(target, 3, mutate: mutate, deleteMode: deleteMode);

    Future<int> userVersionOf(AppDatabase db) async =>
        (await db.customSelect('PRAGMA user_version').getSingle()).read<int>(
          'user_version',
        );

    test(
      'fresh database opens at current version and matches reference schema',
      () async {
        final fresh = AppDatabase.file(file);
        expect(await userVersionOf(fresh), AppDatabase.currentSchemaVersion);
        await fresh.verifySchemaMatchesReference();
        await fresh.close();

        final reopened = AppDatabase.file(file);
        addTearDown(reopened.close);
        expect(await userVersionOf(reopened), AppDatabase.currentSchemaVersion);
      },
    );

    test(
      'frozen schema_v3 fixture matches reference minus v5+ changes',
      () async {
        final ref = openTestDb();
        addTearDown(ref.close);
        final expected = await dumpSchema(ref);

        final v3File = File('${dir.path}/v3_only.db');
        final raw = sqlite.sqlite3.open(v3File.path);
        try {
          raw.execute(
            File('test/database/fixtures/schema_v3.sql').readAsStringSync(),
          );
        } finally {
          raw.close();
        }
        final rawDb = _RawCheckDatabase(NativeDatabase(v3File));
        addTearDown(rawDb.close);
        final actual = await dumpSchema(rawDb);

        const laterNewObjects = {
          'table:lyrics_readings',
          'index:lyrics_readings_lookup',
          'table:track_reading_prefs',
          'table:track_edits',
          'table:ai_skills',
          'table:ai_store_skills',
          'table:restore_pending',
          'index:restore_pending_key',
          'index:restore_pending_track',
          'table:play_matches',
          'index:play_matches_track',
        };
        // Changed in v5, and `plugins` in v11.
        const alteredObjects = {
          'table:lyrics_pins',
          'table:online_lyrics',
          'table:plugins',
        };
        final expectedMinusLater = {
          for (final e in expected.entries)
            if (!laterNewObjects.contains(e.key) &&
                !alteredObjects.contains(e.key))
              e.key: e.value,
        };
        final actualMinusAltered = {
          for (final e in actual.entries)
            if (!alteredObjects.contains(e.key)) e.key: e.value,
        };
        expect(actualMinusAltered, expectedMinusLater);
        expect(actual.keys, containsAll(alteredObjects));
      },
    );

    test('v3 DB with seekbar + other rows deletes seekbar rows, plugin_data and dirs while keeping others', () async {
      final seekbarLiveDir = createPluginPackageDir(_seekbarId1, 'v2-2000');
      final seekbarOldDir = createPluginPackageDir(_seekbarId1, 'v1-1000');
      final lyricsDir = createPluginPackageDir(_lyricsId, 'v1-1000');
      final streamingDir = createPluginPackageDir(_streamingId, 'v1-1000');

      seedFrozenV3(
        file,
        mutate: (raw) {
          insertPlugin(
            raw,
            installId: _seekbarId1,
            kind: 'seekbar',
            name: 'Neon',
            packageDir: 'v2-2000',
            withData: true,
          );
          insertPlugin(
            raw,
            installId: _seekbarId2,
            kind: 'seekbar',
            name: 'Gone Seekbar',
            packageDir: null,
            removedAt: 200,
          );
          insertPlugin(
            raw,
            installId: _lyricsId,
            kind: 'lyrics',
            name: 'LRCLIB',
            withData: true,
          );
          insertPlugin(
            raw,
            installId: _streamingId,
            kind: 'streaming',
            name: 'YouTube',
          );
        },
      );

      final upgraded = AppDatabase.file(file);
      expect(await userVersionOf(upgraded), AppDatabase.currentSchemaVersion);
      await upgraded.verifySchemaMatchesReference();

      final remainingPlugins = await upgraded
          .customSelect(
            'SELECT install_id, kind FROM plugins ORDER BY install_id',
          )
          .get();
      expect(
        [
          for (final r in remainingPlugins)
            (r.read<String>('install_id'), r.read<String>('kind')),
        ],
        [(_lyricsId, 'lyrics'), (_streamingId, 'streaming')],
      );

      final remainingData = await upgraded
          .customSelect(
            'SELECT install_id FROM plugin_data ORDER BY install_id',
          )
          .get();
      expect(
        [for (final r in remainingData) r.read<String>('install_id')],
        [_lyricsId],
      );

      // Seekbar package directories and empty parent dir are gone.
      expect(seekbarLiveDir.existsSync(), isFalse);
      expect(seekbarOldDir.existsSync(), isFalse);
      expect(
        Directory('${dir.path}/plugins/$_seekbarId1').existsSync(),
        isFalse,
      );

      // Other plugin directories are untouched.
      expect(lyricsDir.existsSync(), isTrue);
      expect(File('${lyricsDir.path}/plugin.json').existsSync(), isTrue);
      expect(streamingDir.existsSync(), isTrue);
      expect(File('${streamingDir.path}/plugin.json').existsSync(), isTrue);

      await upgraded.close();

      // Reopen at current version passes schema guard and preserves everything.
      final reopened = AppDatabase.file(file);
      addTearDown(reopened.close);
      expect(await userVersionOf(reopened), AppDatabase.currentSchemaVersion);
      final afterReopen = await reopened
          .customSelect('SELECT COUNT(*) AS n FROM plugins')
          .getSingle();
      expect(afterReopen.read<int>('n'), 2);
    });

    for (final fromVersion in [1, 2]) {
      test(
        'v$fromVersion DB with seekbar rows upgrades to v4, removes seekbar rows/data/dirs and keeps other plugins',
        () async {
          final seekbarDir = createPluginPackageDir(_seekbarId1, 'v1-1000');
          final lyricsDir = createPluginPackageDir(_lyricsId, 'v1-1000');
          seedFrozenVersion(
            file,
            fromVersion,
            mutate: (raw) {
              insertPlugin(
                raw,
                installId: _seekbarId1,
                kind: 'seekbar',
                name: 'Legacy Seekbar',
                packageDir: 'v1-1000',
                withData: true,
              );
              insertPlugin(
                raw,
                installId: _lyricsId,
                kind: 'lyrics',
                name: 'LRCLIB',
                withData: true,
              );
            },
          );

          final upgraded = AppDatabase.file(file);
          addTearDown(upgraded.close);
          expect(
            await userVersionOf(upgraded),
            AppDatabase.currentSchemaVersion,
          );
          await upgraded.verifySchemaMatchesReference();

          final remaining = await upgraded
              .customSelect(
                'SELECT install_id, kind FROM plugins ORDER BY install_id',
              )
              .get();
          expect(
            [
              for (final r in remaining)
                (r.read<String>('install_id'), r.read<String>('kind')),
            ],
            [(_lyricsId, 'lyrics')],
          );
          final remainingData = await upgraded
              .customSelect('SELECT install_id FROM plugin_data')
              .get();
          expect(
            [for (final r in remainingData) r.read<String>('install_id')],
            [_lyricsId],
          );
          expect(seekbarDir.existsSync(), isFalse);
          expect(
            Directory('${dir.path}/plugins/$_seekbarId1').existsSync(),
            isFalse,
          );
          expect(lyricsDir.existsSync(), isTrue);
        },
      );
    }

    test('migration v4 is idempotent when re-run on v3 with no seekbar rows or missing dirs', () async {
      final lyricsDir = createPluginPackageDir(_lyricsId, 'v1-1000');
      seedFrozenV3(
        file,
        mutate: (raw) {
          insertPlugin(
            raw,
            installId: _seekbarId1,
            kind: 'seekbar',
            name: 'No Dir On Disk',
            packageDir: 'v1-1000',
          );
          insertPlugin(
            raw,
            installId: _lyricsId,
            kind: 'lyrics',
            name: 'LRCLIB',
          );
        },
      );

      final first = AppDatabase.file(file);
      expect(await userVersionOf(first), AppDatabase.currentSchemaVersion);
      await first.verifySchemaMatchesReference();
      await first.close();

      // Simulate an interrupted upgrade where user_version was not bumped yet.
      final raw = sqlite.sqlite3.open(file.path);
      try {
        raw.execute('PRAGMA user_version = 3');
      } finally {
        raw.close();
      }

      final second = AppDatabase.file(file);
      addTearDown(second.close);
      expect(await userVersionOf(second), AppDatabase.currentSchemaVersion);
      await second.verifySchemaMatchesReference();
      final rows = await second
          .customSelect('SELECT install_id FROM plugins')
          .get();
      expect([for (final r in rows) r.read<String>('install_id')], [_lyricsId]);
      expect(lyricsDir.existsSync(), isTrue);
    });

    test('migration v4 ignores bad install_id / package_dir shapes and never follows symlinks', () async {
      // Every outside target contains a real `v1-1000/keep.txt` so a buggy
      // cleanup that only deletes version folders would still remove it.
      final outsideParent = Directory('${dir.path}/outside_secret')
        ..createSync();
      final outsideParentVersion = Directory('${outsideParent.path}/v1-1000')
        ..createSync();
      final outsideParentSecret = File('${outsideParentVersion.path}/keep.txt')
        ..writeAsStringSync('keep');

      final escapingVersionTarget = Directory('${dir.path}/escape_target')
        ..createSync();
      final escapingVersionSecret = File(
        '${escapingVersionTarget.path}/keep.txt',
      )..writeAsStringSync('keep');

      final pluginsDir = Directory('${dir.path}/plugins')..createSync();
      final parentSymlink = Link('${pluginsDir.path}/$_seekbarSymlinkId')
        ..createSync(outsideParent.path);
      final validParent = Directory('${pluginsDir.path}/$_seekbarId1')
        ..createSync();
      final versionSymlink = Link('${validParent.path}/v1-1000')
        ..createSync(escapingVersionTarget.path);

      seedFrozenV3(
        file,
        mutate: (raw) {
          insertPlugin(
            raw,
            installId: '../outside_secret',
            kind: 'seekbar',
            name: 'Bad Id',
            packageDir: 'v1-1000',
          );
          insertPlugin(
            raw,
            installId: _seekbarSymlinkId,
            kind: 'seekbar',
            name: 'Symlink Parent',
            packageDir: 'v1-1000',
          );
          insertPlugin(
            raw,
            installId: _seekbarId1,
            kind: 'seekbar',
            name: 'Symlink Version',
            packageDir: 'v1-1000',
          );
          insertPlugin(
            raw,
            installId: _seekbarId2,
            kind: 'seekbar',
            name: 'Bad Package Dir',
            packageDir: '../../outside_secret/v1-1000',
          );
        },
      );

      final upgraded = AppDatabase.file(file);
      addTearDown(upgraded.close);
      expect(await userVersionOf(upgraded), AppDatabase.currentSchemaVersion);
      final rows = await upgraded
          .customSelect("SELECT install_id FROM plugins WHERE kind = 'seekbar'")
          .get();
      expect(rows, isEmpty);

      // External targets and symlink entries themselves were never deleted.
      expect(outsideParentSecret.existsSync(), isTrue);
      expect(escapingVersionSecret.existsSync(), isTrue);
      expect(
        FileSystemEntity.typeSync(parentSymlink.path, followLinks: false),
        FileSystemEntityType.link,
      );
      expect(
        FileSystemEntity.typeSync(versionSymlink.path, followLinks: false),
        FileSystemEntityType.link,
      );
    });

    test(
      'migration v4 never follows a symlinked plugins root directory',
      () async {
        final outsideRoot = Directory('${dir.path}/outside_plugins_root')
          ..createSync();
        final targetFile =
            File('${outsideRoot.path}/$_seekbarId1/v1-1000/keep.txt')
              ..createSync(recursive: true)
              ..writeAsStringSync('keep');
        final pluginsLink = Link('${dir.path}/plugins')
          ..createSync(outsideRoot.path);

        seedFrozenV3(
          file,
          mutate: (raw) {
            insertPlugin(
              raw,
              installId: _seekbarId1,
              kind: 'seekbar',
              name: 'Neon',
              packageDir: 'v1-1000',
            );
          },
        );

        final upgraded = AppDatabase.file(file);
        addTearDown(upgraded.close);
        expect(await userVersionOf(upgraded), AppDatabase.currentSchemaVersion);
        expect(targetFile.existsSync(), isTrue);
        expect(
          FileSystemEntity.typeSync(pluginsLink.path, followLinks: false),
          FileSystemEntityType.link,
        );
      },
    );

    test(
      'best-effort cleanup swallows pragma_database_list errors after commit',
      () async {
        final seekbarDir = createPluginPackageDir(_seekbarId1, 'v1-1000');
        seedFrozenV3(
          file,
          mutate: (raw) {
            insertPlugin(
              raw,
              installId: _seekbarId1,
              kind: 'seekbar',
              name: 'Neon',
              packageDir: 'v1-1000',
            );
          },
        );

        final spy = _FailDatabaseListInterceptor();
        final upgraded = AppDatabase(
          NativeDatabase(file, setup: configureConnection).interceptWith(spy),
        );
        addTearDown(upgraded.close);
        expect(await userVersionOf(upgraded), AppDatabase.currentSchemaVersion);
        expect(spy.failedDatabaseList, isTrue);
        final rows = await upgraded
            .customSelect(
              "SELECT install_id FROM plugins WHERE kind = 'seekbar'",
            )
            .get();
        expect(rows, isEmpty);
        // Dir remains because lookup failed, while migration itself succeeded.
        expect(seekbarDir.existsSync(), isTrue);
      },
    );

    test('too-new database (v5) is refused unchanged', () async {
      final nextVersion = AppDatabase.currentSchemaVersion + 1;
      final seed = AppDatabase.file(file);
      await seed.openedConnection();
      await seed.close();

      final raw = sqlite.sqlite3.open(file.path);
      try {
        raw
          ..execute('PRAGMA user_version = $nextVersion')
          ..execute('PRAGMA journal_mode = DELETE');
      } finally {
        raw.close();
      }
      expect(File('${file.path}-wal').existsSync(), isFalse);

      final olderBuild = AppDatabase.file(file);
      addTearDown(olderBuild.close);
      await expectLater(
        olderBuild.openedConnection(),
        throwsA(
          allOf(
            predicate(isNewerSchemaError, 'isNewerSchemaError'),
            predicate((Object e) => !isOldSchemaError(e), '!isOldSchemaError'),
          ),
        ),
      );
      expect(File('${file.path}-wal').existsSync(), isFalse);
      final check = sqlite.sqlite3.open(file.path);
      try {
        expect(
          check.select('PRAGMA user_version').first['user_version'],
          nextVersion,
        );
      } finally {
        check.close();
      }
    });

    test('incompatible v3 baseline is refused before deleting any seekbar rows or dirs', () async {
      final seekbarDir = createPluginPackageDir(_seekbarId1, 'v1-1000');
      seedFrozenV3(
        file,
        deleteMode: true,
        mutate: (raw) {
          insertPlugin(
            raw,
            installId: _seekbarId1,
            kind: 'seekbar',
            name: 'Neon',
          );
          raw
            ..execute('ALTER TABLE tracks ADD COLUMN stray TEXT')
            ..execute('PRAGMA user_version = 3');
        },
      );

      final failing = AppDatabase.file(file);
      addTearDown(failing.close);
      await expectLater(
        failing.openedConnection(),
        throwsA(
          allOf(
            predicate(
              isIncompatibleMigrationError,
              'isIncompatibleMigrationError',
            ),
            predicate(
              (Object e) => e.toString().contains(
                '(v3 -> v${AppDatabase.currentSchemaVersion})',
              ),
              'mentions (v3 -> v${AppDatabase.currentSchemaVersion})',
            ),
          ),
        ),
      );
      expect(seekbarDir.existsSync(), isTrue);
      final check = sqlite.sqlite3.open(file.path);
      try {
        expect(check.select('PRAGMA user_version').first['user_version'], 3);
        expect(
          check
              .select(
                "SELECT COUNT(*) AS n FROM plugins WHERE kind = 'seekbar'",
              )
              .first['n'],
          1,
        );
      } finally {
        check.close();
      }
    });
  });
}

class _RawCheckDatabase extends AppDatabase {
  _RawCheckDatabase(super.executor);

  @override
  MigrationStrategy get migration => MigrationStrategy(
    onCreate: (_) async {},
    onUpgrade: (_, _, _) async {},
    beforeOpen: (_) async {},
  );
}

class _FailDatabaseListInterceptor extends QueryInterceptor {
  bool failedDatabaseList = false;

  @override
  Future<bool> ensureOpen(QueryExecutor executor, QueryExecutorUser user) =>
      executor.ensureOpen(_InterceptedUser(user, this));

  @override
  Future<List<Map<String, Object?>>> runSelect(
    QueryExecutor executor,
    String statement,
    List<Object?> args,
  ) {
    if (statement.toLowerCase().contains('pragma_database_list')) {
      failedDatabaseList = true;
      return Future<List<Map<String, Object?>>>.error(
        StateError('simulated pragma_database_list failure'),
      );
    }
    return executor.runSelect(statement, args);
  }
}

class _InterceptedUser implements QueryExecutorUser {
  _InterceptedUser(this._inner, this._interceptor);

  final QueryExecutorUser _inner;
  final QueryInterceptor _interceptor;

  @override
  int get schemaVersion => _inner.schemaVersion;

  @override
  Future<void> beforeOpen(QueryExecutor executor, OpeningDetails details) =>
      _inner.beforeOpen(executor.interceptWith(_interceptor), details);
}
