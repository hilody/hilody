import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/kanaru.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/extension/state/extension_providers.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/router/state/app_flush.dart';

import '../support/memory_settings_store.dart';
import 'support/test_db.dart';

/// Records [checkpointWal] calls; can be told to fail.
class _SpyDatabase extends AppDatabase {
  _SpyDatabase(this.log, {this.fail = false})
    : super(NativeDatabase.memory(setup: configureConnection));

  final List<String> log;
  final bool fail;

  @override
  Future<WalCheckpoint?> checkpointWal() async {
    log.add('checkpoint');
    if (fail) throw StateError('locked');
    return null;
  }
}

ProviderContainer _container(AppDatabase db, List<String> log) {
  final registry = ExtensionRegistry()
    ..addFlushHook((_) async => log.add('hook'));
  final container = ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      extensionRegistryProvider.overrideWithValue(registry),
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
    ],
  );
  addTearDown(container.dispose);
  return container;
}

void main() {
  group('checkpointWal', () {
    late Directory dir;
    late File file;
    late AppDatabase db;

    setUp(() async {
      driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
      dir = Directory.systemTemp.createTempSync('kanaru_wal_');
      file = File('${dir.path}/kanaru.db');
      db = AppDatabase.file(file);
      await db.openedConnection();
    });
    tearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });

    test('moves the pages of the -wal log into the main file', () async {
      final source = await addSource(db);
      for (var i = 0; i < 50; i++) {
        await addTrack(db, source, locator: 'a$i.flac');
      }
      final wal = File('${file.path}-wal');
      expect(wal.lengthSync(), greaterThan(0));
      final before = file.lengthSync();

      final result = await db.checkpointWal();

      expect(result, isNotNull);
      expect(result!.busy, isFalse);
      expect(result.logFrames, greaterThan(0));
      expect(result.checkpointedFrames, result.logFrames);
      expect(file.lengthSync(), greaterThan(before));
    });

    test('a second call with nothing new copies nothing more', () async {
      final source = await addSource(db);
      await addTrack(db, source, locator: 'a.flac');
      final first = await db.checkpointWal();
      final sizeAfterFirst = file.lengthSync();
      final second = await db.checkpointWal();
      expect(first!.checkpointedFrames, greaterThan(0));
      expect(second!.logFrames, first.logFrames);
      expect(second.checkpointedFrames, first.checkpointedFrames);
      expect(file.lengthSync(), sizeAfterFirst);
    });
  });

  test('an in-memory database is skipped', () async {
    final db = openTestDb();
    addTearDown(db.close);
    expect(await db.checkpointWal(), isNull);
  });

  group('flush', () {
    test('flushApp checkpoints after the flush hooks', () async {
      final log = <String>[];
      final db = _SpyDatabase(log);
      addTearDown(db.close);
      await flushApp(_container(db, log));
      expect(log, ['hook', 'checkpoint']);
    });

    test('a failing checkpoint is logged and does not throw', () async {
      final log = <String>[];
      final db = _SpyDatabase(log, fail: true);
      addTearDown(db.close);
      await flushApp(_container(db, log));
      expect(log, ['hook', 'checkpoint']);
    });

    test('no database in the container does not throw', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      await checkpointWalOnFlush(container);
    });
  });
}
