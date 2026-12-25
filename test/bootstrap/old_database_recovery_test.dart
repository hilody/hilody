import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/hilody_bootstrap.dart';
import 'package:hilody/hilody_ios_start.dart';
import 'package:hilody/src/database/old_database_file.dart';
import 'package:hilody/src/platform/data/json_settings_store.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/platform/domain/settings_store.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../support/test_app_paths.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory tmp;
  late TestAppPaths paths;
  late File file;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('hilody_old_db');
    paths = TestAppPaths.under(tmp);
    file = File('${paths.dataDir.path}/$databaseFileName');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<BootstrapResult> start({
    Future<bool> Function(Object, AppPaths, SettingsStore)? recover,
    Future<void> Function(AppDatabase db, SettingsStore settings)? repair,
    List<HilodyExtension> extensions = const [],
  }) => bootstrap(
    extensions: extensions,
    loadNative: () async => 'v',
    createPaths: () async => paths,
    openSettings: (p) =>
        JsonSettingsStore.open(File('${p.configDir.path}/settings.json')),
    loadDeviceId: (_) async => 'ID',
    openDatabase: (_) => AppDatabase.file(file),
    recoverDatabase: recover,
    repairDatabase: repair,
  );

  /// A database whose tables differ from this build's.
  Future<void> writeOldDatabase() async {
    final db = AppDatabase.file(file);
    await db.customStatement('ALTER TABLE tracks ADD COLUMN gone TEXT');
    await db.close();
  }

  List<String> oldFolders() => [
    for (final f in paths.dataDir.listSync())
      if (f.path.split('/').last.startsWith('old-')) f.path,
  ];

  test('a database of an older build is kept and a new one opens', () async {
    await writeOldDatabase();
    final size = file.lengthSync();
    final result = await start(recover: recoverOldDatabase);
    addTearDown(result.database.close);
    expect(await result.database.select(result.database.tracks).get(), isEmpty);
    expect(File('${oldFolders().single}/hilody.db').lengthSync(), size);
  });

  test('without recovery the start still fails', () async {
    await writeOldDatabase();
    await expectLater(start(), throwsA(predicate(isOldSchemaError)));
    expect(oldFolders(), isEmpty);
    expect(file.existsSync(), isTrue);
  });

  test('another database error is not recovered', () async {
    file.writeAsStringSync('not a database, long enough to be read as one' * 9);
    await expectLater(
      start(recover: recoverOldDatabase),
      throwsA(predicate((Object e) => !isOldSchemaError(e))),
    );
    expect(oldFolders(), isEmpty);
    expect(file.existsSync(), isTrue);
  });

  test(
    'a database from a newer Hilody build bypasses recovery and stays intact',
    () async {
      final db = AppDatabase.file(file);
      await db.openedConnection();
      await db.close();

      final newerVersion = AppDatabase.currentSchemaVersion + 1;
      final raw = sqlite.sqlite3.open(file.path);
      try {
        raw
          ..execute('CREATE TABLE future_schema (id INTEGER PRIMARY KEY)')
          ..execute('INSERT INTO future_schema (id) VALUES (7)')
          ..execute('PRAGMA user_version = $newerVersion');
      } finally {
        raw.close();
      }

      await expectLater(
        start(recover: recoverOldDatabase),
        throwsA(
          allOf(
            predicate(isNewerSchemaError, 'isNewerSchemaError'),
            predicate((Object e) => !isOldSchemaError(e), '!isOldSchemaError'),
          ),
        ),
      );
      expect(oldFolders(), isEmpty);
      expect(file.existsSync(), isTrue);

      final check = sqlite.sqlite3.open(file.path);
      try {
        expect(
          check.select('PRAGMA user_version').first['user_version'],
          newerVersion,
        );
        expect(check.select('SELECT id FROM future_schema').first['id'], 7);
      } finally {
        check.close();
      }
    },
  );

  test('a migrated database with a dropped index repairs it and survives a second bootstrap without recovery', () async {
    final schemaSql = File('test/database/fixtures/schema_v1.sql')
        .readAsStringSync();
    final raw = sqlite.sqlite3.open(file.path);
    try {
      configureConnection(raw);
      raw
        ..execute(schemaSql)
        ..execute(
          'INSERT INTO sources (uid, kind, name, added_at, updated_at) '
          "VALUES ('src:sentinel', 'local', 'Music', 1, 1)",
        )
        ..execute(
          'INSERT INTO tracks (uid, source_id, locator, rel_path, title, '
          'added_at, updated_at) '
          "VALUES ('trk:sentinel', 1, 'keep.flac', 'keep.flac', 'Keep', 1, 1)",
        )
        ..execute('DROP INDEX tracks_language')
        ..execute('PRAGMA user_version = 1');
    } finally {
      raw.close();
    }
    final companion = File('${paths.dataDir.path}/skins/s1/skin.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"id":"sentinel"}');

    // Launch 1: repairs missing v1 index, upgrades to current version, keeps data.
    final first = await start(recover: recoverOldDatabase);
    expect(oldFolders(), isEmpty);
    expect(
      (await first.database.customSelect('PRAGMA user_version').getSingle())
          .read<int>('user_version'),
      AppDatabase.currentSchemaVersion,
    );
    expect(
      (await first.database.select(first.database.tracks).getSingle()).uid,
      'trk:sentinel',
    );
    expect(companion.readAsStringSync(), '{"id":"sentinel"}');
    await first.database.close();

    // Launch 2: same-version schema guard passes; no recovery triggered.
    final second = await start(recover: recoverOldDatabase);
    addTearDown(second.database.close);
    expect(oldFolders(), isEmpty);
    expect(
      (await second.database.select(second.database.tracks).getSingle()).uid,
      'trk:sentinel',
    );
    expect(companion.readAsStringSync(), '{"id":"sentinel"}');
  });

  test('an incompatible v1 database is refused before stamping v2 without recovery', () async {
    final schemaSql = File('test/database/fixtures/schema_v1.sql')
        .readAsStringSync();
    final raw = sqlite.sqlite3.open(file.path);
    try {
      configureConnection(raw);
      raw
        ..execute(schemaSql)
        ..execute(
          'INSERT INTO sources (uid, kind, name, added_at, updated_at) '
          "VALUES ('src:old', 'local', 'Music', 1, 1)",
        )
        ..execute('DROP TABLE remote_scan_nodes')
        ..execute('DROP TABLE remote_library_folders')
        ..execute('PRAGMA user_version = 1');
    } finally {
      raw.close();
    }
    final companion = File('${paths.dataDir.path}/skins/s1/skin.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"id":"keep"}');

    await expectLater(
      start(recover: recoverOldDatabase),
      throwsA(
        allOf(
          predicate(
            isIncompatibleMigrationError,
            'isIncompatibleMigrationError',
          ),
          predicate((Object e) => !isOldSchemaError(e), '!isOldSchemaError'),
          predicate(
            (Object e) => !isNewerSchemaError(e),
            '!isNewerSchemaError',
          ),
        ),
      ),
    );
    expect(oldFolders(), isEmpty);
    expect(companion.readAsStringSync(), '{"id":"keep"}');

    final check = sqlite.sqlite3.open(file.path);
    try {
      expect(check.select('PRAGMA user_version').first['user_version'], 1);
      expect(
        check.select(
          "SELECT name FROM sqlite_master WHERE type = 'table' AND name = 'skins'",
        ),
        isEmpty,
      );
      expect(check.select('SELECT uid FROM sources').first['uid'], 'src:old');
    } finally {
      check.close();
    }
  });

  test('a populated v1 database with a case-colliding Skins table is refused '
      'across two bootstraps without recovery', () async {
    final schemaSql = File('test/database/fixtures/schema_v1.sql')
        .readAsStringSync();
    final raw = sqlite.sqlite3.open(file.path);
    late List<Map<String, Object?>> schemaBefore;
    try {
      raw
        ..execute(schemaSql)
        ..execute(
          'INSERT INTO sources (uid, kind, name, added_at, updated_at) '
          "VALUES ('src:collide', 'local', 'Music', 1, 1)",
        )
        ..execute(
          'INSERT INTO tracks (uid, source_id, locator, rel_path, title, '
          'added_at, updated_at) '
          "VALUES ('trk:collide', 1, 'keep.flac', 'keep.flac', 'Keep', 1, 1)",
        )
        ..execute('CREATE TABLE Skins (repo_url TEXT, id TEXT)')
        ..execute(
          "INSERT INTO Skins (repo_url, id) VALUES ('https://r.example.com', 'legacy')",
        )
        ..execute('PRAGMA user_version = 1')
        ..execute('PRAGMA journal_mode = DELETE');
      schemaBefore = [
        for (final r in raw.select(
          'SELECT type, name, tbl_name, sql FROM sqlite_master '
          'ORDER BY type, name',
        ))
          {
            'type': r['type'],
            'name': r['name'],
            'tbl_name': r['tbl_name'],
            'sql': r['sql'],
          },
      ];
    } finally {
      raw.close();
    }
    final companion = File('${paths.dataDir.path}/skins/s1/skin.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{"id":"keep-collision"}');

    for (var attempt = 0; attempt < 2; attempt++) {
      await expectLater(
        start(recover: recoverOldDatabase),
        throwsA(
          allOf(
            predicate(
              isIncompatibleMigrationError,
              'isIncompatibleMigrationError',
            ),
            predicate((Object e) => !isOldSchemaError(e), '!isOldSchemaError'),
            predicate(
              (Object e) => !isNewerSchemaError(e),
              '!isNewerSchemaError',
            ),
          ),
        ),
        reason: 'bootstrap attempt ${attempt + 1}',
      );
      expect(oldFolders(), isEmpty);
      expect(companion.readAsStringSync(), '{"id":"keep-collision"}');
      expect(File('${file.path}-wal').existsSync(), isFalse);

      final check = sqlite.sqlite3.open(file.path);
      try {
        expect(
          (check.select('PRAGMA journal_mode').first['journal_mode']! as String)
              .toLowerCase(),
          'delete',
        );
        expect(check.select('PRAGMA user_version').first['user_version'], 1);
        final schemaAfter = [
          for (final r in check.select(
            'SELECT type, name, tbl_name, sql FROM sqlite_master '
            'ORDER BY type, name',
          ))
            {
              'type': r['type'],
              'name': r['name'],
              'tbl_name': r['tbl_name'],
              'sql': r['sql'],
            },
        ];
        expect(schemaAfter, schemaBefore);
        expect(check.select('SELECT id FROM Skins').first['id'], 'legacy');
        expect(
          check.select('SELECT uid FROM tracks').first['uid'],
          'trk:collide',
        );
      } finally {
        check.close();
      }
    }
  });

  test('files only the old database knows move with it', () async {
    await writeOldDatabase();
    final files = [
      'custom_covers/covers/a.jpg',
      'plugins/x/plugin.json',
      'plugin-logs/x.log',
      'skins/x/skin.json',
      'offline/1.flac',
    ];
    for (final f in files) {
      File('${paths.dataDir.path}/$f')
        ..createSync(recursive: true)
        ..writeAsStringSync(f);
    }
    File('${paths.dataDir.path}/device_id').writeAsStringSync('me');
    final result = await start(recover: recoverOldDatabase);
    addTearDown(result.database.close);
    for (final f in files) {
      expect(File('${paths.dataDir.path}/$f').existsSync(), isFalse);
      expect(File('${oldFolders().single}/$f').readAsStringSync(), f);
    }
    expect(File('${paths.dataDir.path}/device_id').existsSync(), isTrue);
  });

  test('settings with ids of the old database are cleared', () async {
    await writeOldDatabase();
    final before = await JsonSettingsStore.open(
      File('${paths.configDir.path}/settings.json'),
    );
    await writeSetting(before, currentEntrySetting, 4);
    await writeSetting(before, playNextRunSetting, [5, 6]);
    await before.flush();
    final result = await start(recover: recoverOldDatabase);
    addTearDown(result.database.close);
    expect(readSetting(result.settings, currentEntrySetting), isNull);
    expect(readSetting(result.settings, playNextRunSetting), isEmpty);
  });

  test('the log files move with the database, never over a copy', () async {
    final now = DateTime(2026, 12, 7, 15, 4, 5);
    void write(String text) {
      for (final suffix in ['', '-wal', '-shm']) {
        File('${file.path}$suffix').writeAsStringSync('$text$suffix');
      }
    }

    write('first');
    final first = await setDatabaseAside(file, now: now);
    expect(first.path, endsWith('/old-2026-12-07T150405'));
    write('second');
    final second = await setDatabaseAside(file, now: now);
    expect(second.path, isNot(first.path));
    for (final (folder, text) in [(first, 'first'), (second, 'second')]) {
      for (final suffix in ['', '-wal', '-shm']) {
        expect(
          File('${folder.path}/hilody.db$suffix').readAsStringSync(),
          '$text$suffix',
        );
      }
    }
    expect(file.existsSync(), isFalse);
  });

  test('a move that was cut off goes on in the same folder', () async {
    final cut = Directory('${paths.dataDir.path}/old-2026-12-01T000000')
      ..createSync();
    File('${cut.path}/hilody.db-wal').writeAsStringSync('log');
    file.writeAsStringSync('db');
    final folder = await setDatabaseAside(file);
    expect(folder.path, cut.path);
    expect(File('${cut.path}/hilody.db').readAsStringSync(), 'db');
    expect(File('${cut.path}/hilody.db-wal').readAsStringSync(), 'log');
  });

  test('the repair runs before the startup hooks', () async {
    final log = <String>[];
    final result = await start(
      repair: (_, _) async => log.add('repair'),
      extensions: [_Hook(() => log.add('hook'))],
    );
    addTearDown(result.database.close);
    expect(log, ['repair', 'hook']);
  });
}

class _Hook implements HilodyExtension {
  _Hook(this.onStart);
  final void Function() onStart;
  @override
  String get id => 'probe';
  @override
  void register(ExtensionRegistry registry) =>
      registry.addStartupHook((_) async => onStart());
}
