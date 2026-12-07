import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/kanaru.dart';
import 'package:kanaru/kanaru_bootstrap.dart';
import 'package:kanaru/src/database/old_database_file.dart';
import 'package:kanaru/src/platform/data/json_settings_store.dart';

import '../support/test_app_paths.dart';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  late Directory tmp;
  late TestAppPaths paths;
  late File file;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('kanaru_old_db');
    paths = TestAppPaths.under(tmp);
    file = File('${paths.dataDir.path}/$databaseFileName');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  Future<BootstrapResult> start({
    Future<bool> Function(Object error, AppPaths paths)? recover,
    Future<void> Function(AppDatabase db)? repair,
    List<KanaruExtension> extensions = const [],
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

  Future<bool> setAside(Object error, AppPaths _) async {
    if (!isOldSchemaError(error)) return false;
    await setDatabaseAside(file);
    return true;
  }

  /// A database whose tables differ from this build's.
  Future<void> writeOldDatabase() async {
    final db = AppDatabase.file(file);
    await db.customStatement('ALTER TABLE tracks ADD COLUMN gone TEXT');
    await db.close();
  }

  List<String> oldFiles() => [
    for (final f in paths.dataDir.listSync())
      if (f.path.split('/').last.startsWith('hilody-old-')) f.path,
  ];

  test('a database of an older build is kept and a new one opens', () async {
    await writeOldDatabase();
    final size = file.lengthSync();
    final result = await start(recover: setAside);
    addTearDown(result.database.close);
    expect(await result.database.select(result.database.tracks).get(), isEmpty);
    final kept = oldFiles().where((f) => f.endsWith('.db')).single;
    expect(File(kept).lengthSync(), size);
  });

  test('without recovery the start still fails', () async {
    await writeOldDatabase();
    await expectLater(start(), throwsA(predicate(isOldSchemaError)));
    expect(oldFiles(), isEmpty);
    expect(file.existsSync(), isTrue);
  });

  test('another database error is not recovered', () async {
    file.writeAsStringSync('not a database, long enough to be read as one' * 9);
    await expectLater(
      start(recover: setAside),
      throwsA(predicate((Object e) => !isOldSchemaError(e))),
    );
    expect(oldFiles(), isEmpty);
    expect(file.existsSync(), isTrue);
  });

  test('the log files move with the database', () async {
    for (final suffix in ['', '-wal', '-shm']) {
      File('${file.path}$suffix').writeAsStringSync('x$suffix');
    }
    final now = DateTime(2026, 12, 7, 15, 4, 5);
    final first = await setDatabaseAside(file, now: now);
    expect(first.path, endsWith('/hilody-old-2026-12-07T150405.db'));
    for (final suffix in ['', '-wal', '-shm']) {
      expect(File('${first.path}$suffix').readAsStringSync(), 'x$suffix');
      expect(File('${file.path}$suffix').existsSync(), isFalse);
    }
    // The same second again: never overwrites the first copy.
    file.writeAsStringSync('second');
    final second = await setDatabaseAside(file, now: now);
    expect(second.path, isNot(first.path));
    expect(first.readAsStringSync(), 'x');
  });

  test('the repair runs before the startup hooks', () async {
    final log = <String>[];
    final result = await start(
      repair: (_) async => log.add('repair'),
      extensions: [_Hook(() => log.add('hook'))],
    );
    addTearDown(result.database.close);
    expect(log, ['repair', 'hook']);
  });
}

class _Hook implements KanaruExtension {
  _Hook(this.onStart);
  final void Function() onStart;
  @override
  String get id => 'probe';
  @override
  void register(ExtensionRegistry registry) =>
      registry.addStartupHook((_) async => onStart());
}
