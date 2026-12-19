import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/router/state/app_flush.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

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
      dir = Directory.systemTemp.createTempSync('hilody_wal_');
      file = File('${dir.path}/hilody.db');
      db = AppDatabase.file(file);
      await db.openedConnection();
    });
    tearDown(() async {
      await db.close();
      dir.deleteSync(recursive: true);
    });

    int standaloneTrackCount(String tag) {
      final copy = File('${dir.path}/snapshot_$tag.db');
      file.copySync(copy.path);
      final raw = sqlite.sqlite3.open(
        copy.path,
        mode: sqlite.OpenMode.readOnly,
      );
      try {
        return raw.select('SELECT COUNT(*) AS n FROM tracks').first['n']!
            as int;
      } finally {
        raw.close();
        copy.deleteSync();
      }
    }

    test('moves the pages of the -wal log into the main file', () async {
      final source = await addSource(db);
      await db.checkpointWal();
      final beforeBytes = file.readAsBytesSync();
      expect(standaloneTrackCount('before'), 0);

      for (var i = 0; i < 20; i++) {
        await addTrack(db, source, locator: 'a$i.flac');
      }
      final wal = File('${file.path}-wal');
      expect(wal.lengthSync(), greaterThan(0));
      expect(standaloneTrackCount('pending'), 0);

      final result = await db.checkpointWal();

      expect(result, isNotNull);
      expect(result!.busy, isFalse);
      expect(result.logFrames, greaterThan(0));
      expect(result.checkpointedFrames, result.logFrames);
      expect(listEquals(file.readAsBytesSync(), beforeBytes), isFalse);
      expect(standaloneTrackCount('after'), 20);

      final pageCount =
          (await db.customSelect('PRAGMA page_count').getSingle())
                  .data
                  .values
                  .single!
              as int;
      final pageSize =
          (await db.customSelect('PRAGMA page_size').getSingle())
                  .data
                  .values
                  .single!
              as int;
      expect(file.lengthSync(), greaterThanOrEqualTo(pageCount * pageSize));

      // After all frames are checkpointed, the next write resets the WAL.
      await addTrack(db, source, locator: 'after_reset.flac');
      final afterReset = await db.checkpointWal();
      expect(afterReset!.logFrames, lessThan(result.logFrames));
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
