import 'package:hilody/src/foundation/undo_break.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:hilody/src/backup/domain/backup_format.dart';
import 'package:hilody/src/backup/domain/backup_import.dart';
import 'package:hilody/src/backup/state/backup_export_provider.dart';
import 'package:hilody/src/backup/state/backup_import_provider.dart';
import 'package:hilody/src/backup/state/backup_work_provider.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';

import '../database/support/test_db.dart';
import '../support/async_settle.dart';
import '../support/fake_document_picker.dart';
import '../support/memory_settings_store.dart';
import '../support/test_app_paths.dart';
import 'support/import_lines.dart';

const _filter = DocumentFilter(label: 'ZIP', extensions: ['zip']);
const _doc = PickedDocument(name: 'mine.zip', handle: 'h');

void main() {
  // The tests once per break, so that no break hides another: group `break 0`
  // is the control and must stay green.
  for (final number in const [0, 54]) {
    group('break $number:', () {
      setUp(() => undoBreak = number);
      tearDown(() => undoBreak = 0);
      _tests();
    });
  }
}

void _tests() {
  late AppDatabase db;
  late Directory root;
  late FakeDocumentPicker picker;
  late ProviderContainer container;

  setUp(() {
    db = openTestDb();
    root = Directory.systemTemp.createTempSync('import_state');
    picker = FakeDocumentPicker.inMemory()..onOpen = (_) async => _doc;
    picker.files['h'] = backupOf(File('${root.path}/in.zip'), {
      BackupPart.playlists: [playlist('p1')],
    }).readAsBytesSync();
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(TestAppPaths.under(root)),
        documentPickerProvider.overrideWithValue(picker),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      ],
    );
  });
  tearDown(() async {
    container.dispose();
    await db.close();
    root.deleteSync(recursive: true);
  });

  BackupImportState state() => container.read(backupImportProvider);
  BackupImportNotifier import() =>
      container.read(backupImportProvider.notifier);
  Directory copies() => Directory('${root.path}/cache/backup-import');

  /// The first state of type [T], now or later.
  Future<T> reach<T extends BackupImportState>() {
    final done = Completer<T>();
    final sub = container.listen(backupImportProvider, (_, next) {
      if (next is T && !done.isCompleted) done.complete(next);
    }, fireImmediately: true);
    return done.future
        .timeout(const Duration(seconds: 20))
        .whenComplete(sub.close);
  }

  Future<void> gone(Directory folder) => until(
    () => !folder.existsSync() || folder.listSync().isEmpty,
    what: 'the copy to be removed',
  );

  Future<int> playlists() async =>
      (await db
              .customSelect(
                "SELECT COUNT(*) AS n FROM playlists WHERE uid='p1'",
              )
              .getSingle())
          .read<int>('n');

  test('a picked file is read and nothing is written yet', () async {
    expect(await import().pick(_filter), isTrue);
    final ready = await reach<BackupImportReady>();
    expect(ready.name, 'mine.zip');
    expect(ready.bytes, picker.files['h']!.length);
    // Anything that would start on its own has started by now.
    await pumpEventQueue();
    expect(state(), isA<BackupImportReady>());
    expect(await playlists(), 0);
  });

  test('a cancelled dialog changes nothing', () async {
    picker.onOpen = (_) async => null;
    expect(await import().pick(_filter), isFalse);
    expect(state(), isA<BackupImportIdle>());
  });

  test('a dialog that does not open does not blame a file', () async {
    picker.onOpen = (_) async =>
        throw const DocumentPickerException(DocumentPickerFailure.failed);
    expect(await import().pick(_filter), isTrue);
    expect((state() as BackupImportRejected).error, BackupFileError.noDialog);
  });

  test('a file that is no backup is rejected and its copy removed', () async {
    picker.put('h', 'not a zip');
    await import().pick(_filter);
    final rejected = await reach<BackupImportRejected>();
    expect(rejected.error, BackupFileError.notBackup);
    await gone(copies());
  });

  test('a file that cannot be copied is unreadable', () async {
    picker.files.clear();
    await import().pick(_filter);
    final rejected = await reach<BackupImportRejected>();
    expect(rejected.error, BackupFileError.unreadable);
  });

  test('the button imports and removes the copy', () async {
    await import().pick(_filter);
    await reach<BackupImportReady>();
    final run = import().run();
    expect(state(), isA<BackupImportRunning>());
    await run;
    final finished = state() as BackupImportFinished;
    expect(finished.result.status, BackupImportStatus.done);
    expect(await playlists(), 1);
    await gone(copies());
    expect(container.read(backupWorkProvider), isNull);
  });

  test('an import logs how long each step took, numbers only', () async {
    final logged = <LogRecord>[];
    final sub = Logger.root.onRecord.listen(logged.add);
    addTearDown(sub.cancel);
    await import().pick(_filter);
    await reach<BackupImportReady>();
    await import().run();
    final times = logged.singleWhere((r) => r.message.startsWith('import ms:'));
    expect(times.level, Level.INFO);
    expect(
      times.message,
      matches(r'^import ms: read=\d+ library=\d+ slowest_plays=\d+ after=\d+$'),
    );
  });

  test('discarding a picked file removes the copy', () async {
    await import().pick(_filter);
    await reach<BackupImportReady>();
    import().discard();
    expect(state(), isA<BackupImportIdle>());
    await gone(copies());
  });

  test('a new pick does not wait for an earlier copy', () async {
    final copy = picker.onReadFile!;
    final started = Completer<void>();
    final held = Completer<void>();
    final late = Completer<File>();
    picker
      ..onReadFile = (doc, target, max) async {
        if (doc.handle != 'slow') return copy(doc, target, max);
        started.complete();
        await held.future;
        // A late writer: its file is there again after the newer pick.
        target.writeAsStringSync('late');
        late.complete(target);
        return const Ok(null);
      }
      ..onOpen = (_) async =>
          const PickedDocument(name: 'slow.zip', handle: 'slow');
    await import().pick(_filter);
    await started.future;
    import().discard();

    picker.onOpen = (_) async => _doc;
    await import().pick(_filter);
    final ready = await reach<BackupImportReady>();
    held.complete();
    final dropped = await late.future;
    await until(() => !dropped.existsSync(), what: 'the late copy to go');
    // reuse-ok: test-real-sleep: negative-wait: the newer copy must stay; a clean-up that takes more than its own file needs time to land
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(copies().listSync().single.path, ready.copy.path);
    expect(state(), same(ready));
  });

  test('discarding does not stop or forget a running import', () async {
    await import().pick(_filter);
    await reach<BackupImportReady>();
    final run = import().run();
    import().discard();
    expect(state(), isA<BackupImportRunning>());
    // Nor does a second pick or a second press start another one.
    expect(await import().pick(_filter), isFalse);
    unawaited(import().run());
    await run;
    expect(state(), isA<BackupImportFinished>());
    expect(picker.opens, 1);
  });

  test('a summary survives an export and still imports', () async {
    picker
      ..onCreate = ((_, _) async =>
          const SaveTarget(name: 'o.zip', handle: 'o'))
      ..onWriteFile = (_, _) async => const Ok(null);
    await import().pick(_filter);
    await reach<BackupImportReady>();
    await container
        .read(backupExportProvider.notifier)
        .start(
          {BackupChoice.playlists},
          filter: _filter,
          confirmReplace: (_) async => false,
        );
    expect(container.read(backupExportProvider), isA<BackupExportSaved>());
    await import().run();
    expect(state(), isA<BackupImportFinished>());
    expect(await playlists(), 1);
  });

  Future<void> exportNow() => container
      .read(backupExportProvider.notifier)
      .start(
        {BackupChoice.playlists},
        filter: _filter,
        confirmReplace: (_) async => false,
      );

  /// The app writing waiting lines on its own.
  BackupWorkNotifier writing() =>
      container.read(backupWorkProvider.notifier)..take(BackupWork.retry);

  test('an export waits for the app, then asks where to save', () async {
    var asked = 0;
    picker.onCreate = (_, _) async {
      asked++;
      return null;
    };
    final work = writing();
    final export = exportNow();
    expect(container.read(backupExportProvider), isA<BackupExportRunning>());
    await pumpEventQueue();
    expect(asked, 0);
    work.release();
    await export;
    expect(asked, 1);
    expect(container.read(backupWorkProvider), isNull);
  });

  test('an export waiting for the app can be cancelled', () async {
    writing();
    final export = exportNow();
    container.read(backupExportProvider.notifier).cancel();
    // The picker is strict: a dialog would fail the test.
    await export;
    expect(container.read(backupExportProvider), isA<BackupExportIdle>());
    expect(container.read(backupWorkProvider), BackupWork.retry);
  });

  test('an import waits for the app, then writes', () async {
    await import().pick(_filter);
    await reach<BackupImportReady>();
    final work = writing();
    final run = import().run();
    expect(state(), isA<BackupImportRunning>());
    await pumpEventQueue();
    expect(await playlists(), 0);
    work.release();
    await run;
    expect(await playlists(), 1);
  });

  test('no import starts while an export runs', () async {
    await import().pick(_filter);
    await reach<BackupImportReady>();
    final work = container.read(backupWorkProvider.notifier);
    expect(work.take(BackupWork.export), isTrue);
    await import().run();
    expect(state(), isA<BackupImportReady>());
    expect(await playlists(), 0);
    work.release();
  });

  test('an export holds the lock from before its dialog', () async {
    final dialog = Completer<SaveTarget?>();
    picker.onCreate = (_, _) => dialog.future;
    await import().pick(_filter);
    await reach<BackupImportReady>();
    final export = container
        .read(backupExportProvider.notifier)
        .start(
          {BackupChoice.playlists},
          filter: _filter,
          confirmReplace: (_) async => false,
        );
    await import().run();
    expect(state(), isA<BackupImportReady>());
    dialog.complete(null);
    await export;
    expect(container.read(backupWorkProvider), isNull);
  });

  test('no export starts while an import runs', () async {
    await import().pick(_filter);
    await reach<BackupImportReady>();
    final run = import().run();
    // The picker is strict: a dialog would fail the test.
    await container
        .read(backupExportProvider.notifier)
        .start(
          {BackupChoice.playlists},
          filter: _filter,
          confirmReplace: (_) async => false,
        );
    await run;
  });

  test('a failed write keeps the file to try again', () async {
    await import().pick(_filter);
    await reach<BackupImportReady>();
    await db.customStatement(
      'CREATE TRIGGER stop BEFORE INSERT ON playlists '
      "BEGIN SELECT RAISE(ABORT, 'stop'); END",
    );
    await import().run();
    final ready = state() as BackupImportReady;
    expect(ready.failed, isTrue);
    expect(ready.copy.existsSync(), isTrue);
    await db.customStatement('DROP TRIGGER stop');
    await import().run();
    expect(state(), isA<BackupImportFinished>());
  });

  test('an import writes the settings of the file when asked', () async {
    picker.files['h'] = backupOf(File('${root.path}/set.zip'), {
      BackupPart.settings: [
        {'key': 'app.text_scale', 'value': 125},
      ],
      BackupPart.sources: [source('W-old', 'webdav')],
      BackupPart.cloudFolders: [
        {
          'uid': 'x-1',
          'source': 'W-old',
          'folder_key': 'Nhac',
          'display_path': 'Nhac',
          'added_at': 1,
          'updated_at': 1,
        },
      ],
    }).readAsBytesSync();
    final store = container.read(settingsStoreProvider);
    for (final useSettings in [false, true]) {
      await import().pick(_filter);
      await reach<BackupImportReady>();
      await import().run(useSettings: useSettings);
      final done = await reach<BackupImportFinished>();
      expect(done.extras.settings, useSettings ? 1 : 0);
      expect(store.read('app.text_scale'), useSettings ? 125 : null);
      // The account is not here: its folder waits, or is not taken at all.
      final waiting = await db
          .customSelect(
            "SELECT 1 FROM restore_pending WHERE part = 'cloud_folders'",
          )
          .get();
      expect(waiting, hasLength(useSettings ? 1 : 0));
      import().discard();
    }
  });
}
