import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/undo_break.dart';
import 'package:hilody/src/backup/data/backup_counts.dart';
import 'package:hilody/src/backup/data/backup_exporter.dart';
import 'package:hilody/src/backup/domain/backup_format.dart';
import 'package:hilody/src/backup/state/backup_export_provider.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/foundation/app_logger.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/data/document_picker_android.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:logging/logging.dart';

import '../database/support/test_db.dart';
import '../support/fake_document_picker.dart';
import '../support/memory_settings_store.dart';
import '../support/test_app_paths.dart';
import 'support/rebuild.dart';

const _filter = DocumentFilter(label: 'ZIP', extensions: ['zip']);
const _target = SaveTarget(name: 'mine.zip', handle: 'h');

/// A full storage: the folder of the temporary file cannot be made.
final class _FullBackupFolder extends IOOverrides {
  @override
  Directory createDirectory(String path) => path.endsWith('/backup')
      ? _FullDirectory(path)
      : super.createDirectory(path);
}

class _FullDirectory extends Fake implements Directory {
  _FullDirectory(this.path);

  @override
  final String path;

  @override
  Future<bool> exists() async => false;

  @override
  Future<Directory> create({bool recursive = false}) async =>
      throw FileSystemException(
        'cannot create',
        path,
        const OSError('No space left on device', 28),
      );
}

void main() {
  // The whole file once per break, so that no break hides another: group
  // `break 0` is the control and must stay green.
  for (var number = 0; number <= 16; number++) {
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
  late MemorySettingsStore settings;

  ProviderContainer containerWith(
    DocumentPicker picker, {
    BackupLimits limits = const BackupLimits(),
  }) => ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      appPathsProvider.overrideWithValue(TestAppPaths.under(root)),
      documentPickerProvider.overrideWithValue(picker),
      settingsStoreProvider.overrideWithValue(settings),
      backupLimitsProvider.overrideWithValue(limits),
    ],
  );

  setUp(() {
    db = openTestDb();
    root = Directory.systemTemp.createTempSync('backup_state');
    picker = FakeDocumentPicker.inMemory()..onCreate = (_, _) async => _target;
    settings = MemorySettingsStore();
    container = containerWith(picker);
  });
  tearDown(() async {
    container.dispose();
    await db.close();
    root.deleteSync(recursive: true);
  });

  Directory folder() =>
      Directory('${TestAppPaths.under(root).cacheDir.path}/backup');

  BackupExportNotifier notifier() =>
      container.read(backupExportProvider.notifier);

  BackupExportState state() => container.read(backupExportProvider);

  Future<void> start({bool replace = true}) => notifier().start(
    {BackupChoice.playlists, BackupChoice.history},
    filter: _filter,
    confirmReplace: (_) async => replace,
  );

  test('a saved export keeps the count of what was left out', () async {
    // A cover whose picture is gone.
    await db.customStatement(
      'INSERT INTO custom_covers (kind, item_key, cover_key, updated_at) '
      "VALUES ('artist', 'YQ', 'cc/cccccccccccccccccccccccccccccccc', 1)",
    );

    await notifier().start(
      {BackupChoice.edits},
      filter: _filter,
      confirmReplace: (_) async => true,
    );

    expect(
      state(),
      isA<BackupExportSaved>().having((s) => s.dropped, 'dropped', 1),
    );
  });

  test('the settings box writes what the app has stored', () async {
    await settings.write('app.theme', 'dark');
    List<Row>? written;
    picker.onWriteFile = (target, source) async {
      written = readLines(source)['settings'];
      return const Ok(null);
    };

    await notifier().start(
      {BackupChoice.settings},
      filter: _filter,
      confirmReplace: (_) async => true,
    );

    expect(written, [
      {'key': 'app.theme', 'value': 'dark'},
    ]);
  });

  test('saves a file of today and removes the temporary one', () async {
    final stale = File('${folder().path}/old.zip')..createSync(recursive: true);
    List<String>? copied;
    var bytes = 0;
    picker.onWriteFile = (target, source) async {
      copied = [for (final f in folder().listSync()) f.uri.pathSegments.last];
      bytes = source.lengthSync();
      expect(readLines(source), isEmpty);
      return const Ok(null);
    };
    await withClock(Clock.fixed(DateTime(2026, 12, 25, 9)), start);

    expect(picker.suggestedName, 'hilody-backup-2026-12-25.zip');
    expect(copied, ['hilody-backup-2026-12-25.zip']);
    expect(stale.existsSync(), isFalse);
    expect(
      state(),
      isA<BackupExportSaved>()
          .having((s) => s.name, 'name', 'mine.zip')
          .having((s) => s.bytes, 'bytes', bytes),
    );
    expect(folder().existsSync(), isFalse);
    expect(picker.discarded, isEmpty);
  });

  for (final (error, shown) in [
    (DocumentError.unwritable, BackupExportError.write),
    (DocumentError.noSpace, BackupExportError.noSpace),
  ]) {
    test('a failed copy ($error) discards and leaves nothing', () async {
      picker.writeResult = Err(error);
      await start();
      expect((state() as BackupExportFailed).error, shown);
      expect(picker.discarded, [_target]);
      expect(folder().existsSync(), isFalse);
    });
  }

  test('a document that cannot be deleted is named', () async {
    picker
      ..writeResult = const Err(DocumentError.unwritable)
      ..discardResult = false;
    await start();
    final failed = state() as BackupExportFailed;
    expect(failed.error, BackupExportError.broken);
    expect(failed.file, 'mine.zip');
  });

  test('a cancel while writing leaves nothing', () async {
    var copies = 0;
    picker.onWriteFile = (_, _) async {
      copies++;
      return const Ok(null);
    };
    container.listen(backupExportProvider, (_, next) {
      if (next is BackupExportRunning && next.cancellable) notifier().cancel();
    });
    await start();
    expect(state(), isA<BackupExportIdle>());
    expect(copies, 0);
    expect(picker.discarded, [_target]);
    expect(folder().existsSync(), isFalse);
  });

  // The real Android picker over a mocked channel: what reaches the native side
  // is what can change the user's file.
  group('on Android', () {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('hilody/documents');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    late List<String> calls;

    tearDown(() => messenger.setMockMethodCallHandler(channel, null));

    void android({
      required bool hadContent,
      String? writeError,
      Future<void> Function()? whilePicking,
    }) {
      calls = [];
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call.method);
        if (call.method == 'create') {
          await whilePicking?.call();
          return {
            'uri': 'content://x/1',
            'displayName': 'old.zip',
            'hadContent': hadContent,
          };
        }
        if (call.method == 'writeFile' && writeError != null) {
          throw PlatformException(code: writeError);
        }
        return true;
      });
      container.dispose();
      container = containerWith(AndroidDocumentPicker(channel: channel));
    }

    test('an old file is untouched by a cancel', () async {
      android(hadContent: true);
      container.listen(backupExportProvider, (_, next) {
        if (next is BackupExportRunning && next.cancellable) {
          notifier().cancel();
        }
      });
      await start();
      expect(state(), isA<BackupExportIdle>());
      expect(calls, ['create']);
    });

    test('an old file is untouched by an early failure', () async {
      android(
        hadContent: true,
        whilePicking: () => db.customStatement('DROP TABLE play_log'),
      );
      await start();
      expect((state() as BackupExportFailed).error, BackupExportError.failed);
      expect(calls, ['create']);
    });

    test(
      'an old file that could not be opened is not called damaged',
      () async {
        android(hadContent: true, writeError: 'not_opened');
        await start();
        expect((state() as BackupExportFailed).error, BackupExportError.write);
        expect(calls, ['create', 'writeFile']);
      },
    );

    for (final code in ['io', 'no_space']) {
      test('an old file half written ($code) stays and is named', () async {
        android(hadContent: true, writeError: code);
        await start();
        final failed = state() as BackupExportFailed;
        expect(failed.error, BackupExportError.broken);
        expect(failed.file, 'old.zip');
        expect(calls, ['create', 'writeFile']);
      });
    }

    test('a new document half written is deleted', () async {
      android(hadContent: false, writeError: 'io');
      await start();
      expect((state() as BackupExportFailed).error, BackupExportError.write);
      expect(calls, ['create', 'writeFile', 'discard']);
    });
  });

  test('a release log never holds a path or a uri', () async {
    final lines = <String>[];
    final sub = Logger.root.onRecord.listen(
      (r) => lines.add(formatLogLine(r, release: true)),
    );
    addTearDown(sub.cancel);
    // A cache folder that is a file: the error of the OS names the path.
    File('${folder().parent.path}/backup').createSync();
    await start();
    expect((state() as BackupExportFailed).error, BackupExportError.failed);
    picker.onCreate = (_, _) async => throw const DocumentPickerException(
      DocumentPickerFailure.failed,
      'content://x/secret',
    );
    await start();

    expect(lines, hasLength(greaterThanOrEqualTo(2)));
    expect(lines.join('\n'), isNot(contains(root.path)));
    expect(lines.join('\n'), isNot(contains('secret')));
  });

  void expectFailed(BackupExportError error) {
    expect((state() as BackupExportFailed).error, error);
    expect(folder().existsSync(), isFalse);
  }

  test('a database error discards and leaves nothing', () async {
    picker.onCreate = (_, _) async {
      await db.customStatement('DROP TABLE play_log');
      return _target;
    };
    await start();
    expectFailed(BackupExportError.failed);
    expect(picker.discarded, [_target]);
  });

  test('a backup over a limit is too large', () async {
    await addPlaylist(db);
    container.dispose();
    container = containerWith(picker, limits: const BackupLimits(rows: 0));
    await start();
    expectFailed(BackupExportError.tooLarge);
    expect(picker.discarded, [_target]);
  });

  test('no space for the temporary file is said as such', () async {
    await IOOverrides.runWithIOOverrides(start, _FullBackupFolder());
    expectFailed(BackupExportError.noSpace);
    expect(picker.discarded, [_target]);
  });

  test('a failing save dialog ends the export', () async {
    picker.onCreate = (_, _) async =>
        throw const DocumentPickerException(DocumentPickerFailure.failed);
    await start();
    expectFailed(BackupExportError.failed);
    expect(picker.discarded, isEmpty);
  });

  test('a dialog that is already open says nothing', () async {
    picker.onCreate = (_, _) async =>
        throw const DocumentPickerException(DocumentPickerFailure.busy);
    await start();
    expect(state(), isA<BackupExportIdle>());
  });

  group('on iOS', () {
    test('the finished file is exported and then removed', () async {
      var sent = 0;
      picker.onExport = (name, bytes) async {
        expect(File('${folder().path}/$name').existsSync(), isTrue);
        sent = bytes.length;
        return 'chosen.zip';
      };
      await start();
      expect(
        state(),
        isA<BackupExportSaved>()
            .having((s) => s.name, 'name', 'chosen.zip')
            .having((s) => s.bytes, 'bytes', sent),
      );
      expect(sent, greaterThan(0));
      expect(folder().existsSync(), isFalse);
    });

    test('a closed export sheet ends on the form', () async {
      picker.onExport = (_, _) async => null;
      await start();
      expect(state(), isA<BackupExportIdle>());
      expect(folder().existsSync(), isFalse);
    });

    test('a failing export sheet ends the export', () async {
      picker.onExport = (_, _) async =>
          throw const DocumentPickerException(DocumentPickerFailure.failed);
      await start();
      expectFailed(BackupExportError.failed);
    });
  });

  test('a cancel once the copy began changes nothing', () async {
    picker.onWriteFile = (_, _) async {
      notifier().cancel();
      return const Ok(null);
    };
    await start();
    expect(state(), isA<BackupExportSaved>());
  });

  test('a closed save dialog ends on the form', () async {
    picker.onCreate = (_, _) async => null;
    await start();
    expect(state(), isA<BackupExportIdle>());
    expect(picker.discarded, isEmpty);
  });

  test('a file that must stay is not touched', () async {
    picker.onCreate = (_, _) async =>
        const SaveTarget(name: 'a.zip', handle: 'a', exists: true);
    await start(replace: false);
    expect(state(), isA<BackupExportIdle>());
    expect(picker.discarded, isEmpty);
  });

  test('one export runs at a time', () async {
    final dialog = Completer<SaveTarget?>();
    var dialogs = 0;
    picker.onCreate = (_, _) {
      dialogs++;
      return dialog.future;
    };
    final first = start();
    final second = start();
    expect(dialogs, 1);
    dialog.complete(null);
    await Future.wait([first, second]);
  });

  test('the chosen covers come from the data folder', () async {
    const key = 'aa/aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';
    File(
        '${TestAppPaths.under(root).dataDir.path}/custom_covers/'
        'covers/full/$key.jpg',
      )
      ..createSync(recursive: true)
      ..writeAsBytesSync([1, 2, 3]);
    await db.customStatement(
      'INSERT INTO custom_covers (kind, item_key, cover_key, updated_at) '
      "VALUES ('artist', 'YW5u', ?, 1)",
      [key],
    );
    List<int>? image;
    picker.onWriteFile = (target, source) async {
      image = unzip(source)['covers/$key.jpg'];
      return const Ok(null);
    };

    await notifier().start(
      {BackupChoice.edits},
      filter: _filter,
      confirmReplace: (_) async => true,
    );

    expect(image, [1, 2, 3]);
  });

  test('the writer stops between batches', () async {
    await addPlaylist(db);
    await addPlaylist(db);
    final file = File('${root.path}/a.zip');
    var asked = 0;
    await expectLater(
      // Only the second question is answered yes: a single check after the
      // last batch would never get there.
      exportBackup(
        db,
        file,
        choices: {BackupChoice.playlists},
        appVersion: '1',
        batchRows: 1,
        cancelled: () => ++asked == 2,
      ),
      throwsA(isA<BackupCancelled>()),
    );
    expect(file.existsSync(), isFalse);
  });

  test('counts what the file would hold', () async {
    await addPlaylist(db, uid: 'mine');
    await addPlaylist(db, uid: 'queue', kind: 'queue');
    final favorites = await addPlaylist(
      db,
      uid: 'favorites',
      kind: 'favorites',
    );
    final track = await addTrack(db, await addSource(db), locator: 'a');
    await addEntry(db, favorites, track, sortKey: 'a');
    await addPlay(db, track, playedAt: 1);
    await addPlay(db, track, playedAt: 2, deletedAt: 3);

    final source = await addSource(db);
    for (final (uid, deletedAt) in [('kept', null), ('gone', 3)]) {
      await db.customStatement(
        'INSERT INTO saved_items (uid, kind, source_id, remote_id, '
        'snapshot_json, saved_at, updated_at, deleted_at) '
        "VALUES (?, 'album', ?, ?, '{}', 1, 1, ?)",
        [uid, source, uid, deletedAt],
      );
    }
    for (final inLibrary in [1, 0]) {
      await addTrack(
        db,
        source,
        locator: 'r$inLibrary',
        status: TrackStatus.remote,
      );
      await db.customStatement(
        'UPDATE tracks SET in_library = ? WHERE locator = ?',
        [inLibrary, 'r$inLibrary'],
      );
    }

    final counts = await countBackup(db);
    expect(counts.playlists, 1);
    expect(counts.favorites, 1);
    expect(counts.savedItems, 1);
    expect(counts.libraryTracks, 1);
    expect(counts.plays, 1);
  });
}
