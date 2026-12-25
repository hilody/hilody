import 'dart:async';
import 'dart:io';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/services.dart' show MethodCall, SystemChannels;
import 'package:flutter/widgets.dart'
    show Locale, MediaQuery, MediaQueryData, Size, TextScaler;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/hilody_bootstrap.dart';
import 'package:hilody/hilody_error_app.dart';
import 'package:hilody/hilody_refused_db_app.dart';
import 'package:hilody/src/database/old_database_file.dart';
import 'package:hilody/src/database/schema_guard.dart';
import 'package:hilody/src/platform/data/json_settings_store.dart';
import 'package:hilody/src/platform/data/native_library.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/plugins/data/install/sweep_and_restore.dart';
import 'package:hilody/src/plugins/data/logs/plugin_run_log.dart';
import 'package:hilody/src/plugins/data/skins/skin_files.dart';
import 'package:hilody/src/plugins/data/skins/skin_rows.dart';
import 'package:hilody/src/plugins/data/skins/skin_sweeper.dart';
import 'package:hilody/src/plugins/data/store/plugin_files.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/screens/settings/state/appearance_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../support/async_settle.dart';
import '../support/memory_settings_store.dart';
import '../support/test_app_paths.dart';

const _validSkinId = 'skin-0123456789abcdef0123456789abcdef';
const _validPluginId = 'plugin-0123456789abcdef0123456789abcdef';
const _validPackageDir = 'v1-1700000000000';
const _validSettingsJson =
    '{"format":"hilody-settings","version":1,"values":{"app.language":"en"}}';

void main() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;

  late Directory tmp;
  late TestAppPaths paths;
  late File dbFile;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('hilody_refused_db_');
    paths = TestAppPaths.under(tmp);
    dbFile = File('${paths.dataDir.path}/$databaseFileName');
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  File validSkinManifest() => File(
    '${paths.dataDir.path}/skins/$_validSkinId/$_validPackageDir/skin.json',
  );

  File validPluginManifest() => File(
    '${paths.dataDir.path}/plugins/$_validPluginId/$_validPackageDir/plugin.json',
  );

  File validPluginLog() =>
      File('${paths.dataDir.path}/$pluginLogsDirName/$_validPluginId.jsonl');

  File externalMusicFile() => File('${tmp.path}/music/song.mp3');

  void seedPackagesAndNeighbors() {
    File('${paths.dataDir.path}/device_id').writeAsStringSync('dev-keep');
    File('${paths.configDir.path}/settings.json')
        .writeAsStringSync(_validSettingsJson);
    validSkinManifest()
      ..createSync(recursive: true)
      ..writeAsStringSync('{"id":"neon"}');
    validPluginManifest()
      ..createSync(recursive: true)
      ..writeAsStringSync('{"id":"sample"}');
    validPluginLog()
      ..createSync(recursive: true)
      ..writeAsStringSync('{"t":1}\n');
    externalMusicFile()
      ..createSync(recursive: true)
      ..writeAsStringSync('audio-bytes');
  }

  void seedDbAndNeighbors() {
    for (final suffix in const ['', '-wal', '-shm', '-journal']) {
      File('${dbFile.path}$suffix').writeAsStringSync('db$suffix');
    }
    seedPackagesAndNeighbors();
  }

  Future<void> writeNewerDatabase() async {
    final db = AppDatabase.file(dbFile);
    await db.openedConnection();
    await db.close();

    final newerVersion = AppDatabase.currentSchemaVersion + 1;
    final raw = sqlite.sqlite3.open(dbFile.path);
    try {
      raw.execute('PRAGMA user_version = $newerVersion');
    } finally {
      raw.close();
    }
  }

  group('onceNativeLoader', () {
    test('runs bootstrap twice with a one-shot loader double without re-initializing', () async {
      var rawCalls = 0;
      final loadOnce = onceNativeLoader(() async {
        rawCalls++;
        if (rawCalls > 1) {
          throw StateError('Should not initialize flutter_rust_bridge twice');
        }
        return 'rust-1.0';
      });

      Future<BootstrapResult> runOnce() => bootstrap(
        extensions: const [],
        loadNative: loadOnce,
        createPaths: () async => paths,
        openSettings: (_) async => MemorySettingsStore(),
        loadDeviceId: (_) async => 'ID',
        openDatabase: (_) => AppDatabase(NativeDatabase.memory()),
      );

      final first = await runOnce();
      addTearDown(first.database.close);
      final second = await runOnce();
      addTearDown(second.database.close);

      expect(rawCalls, 1);
      expect(first.nativeVersions, 'rust-1.0');
      expect(second.nativeVersions, 'rust-1.0');
    });

    test('shares a single in-flight load across concurrent callers', () async {
      var rawCalls = 0;
      final completer = Completer<String>();
      final loadOnce = onceNativeLoader(() {
        rawCalls++;
        return completer.future;
      });

      final first = loadOnce();
      final second = loadOnce();
      completer.complete('rust-concurrent');

      expect(await Future.wait([first, second]), [
        'rust-concurrent',
        'rust-concurrent',
      ]);
      expect(rawCalls, 1);
    });

    test(
      'does not cache a failed native load so a retry can succeed',
      () async {
        var rawCalls = 0;
        final loadOnce = onceNativeLoader(() async {
          rawCalls++;
          if (rawCalls == 1) throw StateError('transient load error');
          return 'rust-ok';
        });

        await expectLater(loadOnce(), throwsStateError);
        expect(await loadOnce(), 'rust-ok');
        expect(await loadOnce(), 'rust-ok');
        expect(rawCalls, 2);
      },
    );
  });

  group('refusedDatabaseReasonOf & deleteRefusedDatabaseFiles', () {
    test('classifies newer, old, incompatible, and unrelated errors', () {
      expect(
        refusedDatabaseReasonOf(StateError('$newerSchemaMessage (v5 > v4)')),
        RefusedDatabaseReason.newerVersion,
      );
      expect(
        refusedDatabaseReasonOf(StateError('$oldSchemaMessage; delete it')),
        RefusedDatabaseReason.olderOrIncompatible,
      );
      expect(
        refusedDatabaseReasonOf(
          StateError('$incompatibleMigrationBaselineMessage (v2 -> v4)'),
        ),
        RefusedDatabaseReason.olderOrIncompatible,
      );
      expect(refusedDatabaseReasonOf(StateError('some other failure')), isNull);
    });

    test(
      'deletes regular DB and sidecar files and leaves non-DB files intact',
      () async {
        seedDbAndNeighbors();

        await deleteRefusedDatabaseFiles(dbFile);

        for (final suffix in const ['', '-wal', '-shm', '-journal']) {
          expect(File('${dbFile.path}$suffix').existsSync(), isFalse);
        }
        expect(File('${paths.dataDir.path}/device_id').existsSync(), isTrue);
        expect(
          File('${paths.configDir.path}/settings.json').existsSync(),
          isTrue,
        );
        expect(externalMusicFile().existsSync(), isTrue);
      },
    );

    test(
      'preflight refuses symlink at -wal without deleting target or siblings',
      () async {
        seedDbAndNeighbors();
        final outside = File('${tmp.path}/outside_secret.db')
          ..writeAsStringSync('keep');
        File('${dbFile.path}-wal').deleteSync();
        final walLink = Link('${dbFile.path}-wal')..createSync(outside.path);

        await expectLater(
          deleteRefusedDatabaseFiles(dbFile),
          throwsA(isA<FileSystemException>()),
        );

        expect(outside.existsSync(), isTrue);
        expect(
          FileSystemEntity.typeSync(walLink.path, followLinks: false),
          FileSystemEntityType.link,
        );
        // Every sibling regular file stays untouched when preflight fails.
        expect(dbFile.existsSync(), isTrue);
        expect(File('${dbFile.path}-shm').existsSync(), isTrue);
        expect(File('${dbFile.path}-journal').existsSync(), isTrue);
      },
    );

    test(
      'preflight refuses directory at main DB path without deleting siblings',
      () async {
        seedDbAndNeighbors();
        dbFile.deleteSync();
        Directory(dbFile.path).createSync();

        await expectLater(
          deleteRefusedDatabaseFiles(dbFile),
          throwsA(isA<FileSystemException>()),
        );

        expect(
          FileSystemEntity.typeSync(dbFile.path, followLinks: false),
          FileSystemEntityType.directory,
        );
        expect(File('${dbFile.path}-wal').existsSync(), isTrue);
        expect(File('${dbFile.path}-shm').existsSync(), isTrue);
        expect(File('${dbFile.path}-journal').existsSync(), isTrue);
      },
    );
  });

  group('buildStartupErrorApp routing', () {
    testWidgets(
      'routes refused DB error to HilodyRefusedDbApp and other errors to HilodyErrorApp',
      (tester) async {
        final newerErr = StateError('$newerSchemaMessage (v5, supports v4)');
        final refusedApp = buildStartupErrorApp(
          error: newerErr,
          paths: paths,
          settings: null,
          onRestart: () async {},
        );
        expect(refusedApp, isA<HilodyRefusedDbApp>());

        final genericApp = buildStartupErrorApp(
          error: StateError('native library missing'),
          paths: paths,
          settings: null,
          onRestart: () async {},
        );
        expect(genericApp, isA<HilodyErrorApp>());

        // Without resolved paths, falls back to generic error app.
        final noPathsApp = buildStartupErrorApp(
          error: newerErr,
          paths: null,
          settings: null,
          onRestart: () async {},
        );
        expect(noPathsApp, isA<HilodyErrorApp>());
      },
    );

    testWidgets('respects saved app language from settings store', (
      tester,
    ) async {
      final settings = MemorySettingsStore();
      await writeSetting(settings, savedAppLanguageSetting, AppLanguage.vi);
      await tester.pumpWidget(
        buildStartupErrorApp(
          error: StateError('$newerSchemaMessage (v5, supports v4)'),
          paths: paths,
          settings: settings,
          onRestart: () async {},
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Dữ liệu thuộc phiên bản Hilody mới hơn'),
        findsOneWidget,
      );
      expect(find.text('Xoá dữ liệu và bắt đầu lại'), findsOneWidget);

      await tester.tap(find.text('Xoá dữ liệu và bắt đầu lại'));
      await tester.pumpAndSettle();
      expect(
        find.textContaining('cài đặt lưu trong cơ sở dữ liệu'),
        findsOneWidget,
      );
      expect(
        find.textContaining('toàn bộ plugin và skin đã cài'),
        findsOneWidget,
      );
      expect(
        find.textContaining('Các tệp nhạc trên thiết bị sẽ không bị ảnh hưởng'),
        findsOneWidget,
      );
    });
  });

  group('HilodyRefusedDbApp UI and actions', () {
    testWidgets(
      'cancel in confirm dialog deletes nothing and does not restart',
      (tester) async {
        seedDbAndNeighbors();
        var restarted = false;

        await tester.pumpWidget(
          buildStartupErrorApp(
            error: StateError('$newerSchemaMessage (database is v5, up to v4)'),
            paths: paths,
            settings: null,
            onRestart: () async => restarted = true,
          ),
        );
        await tester.pumpAndSettle();

        // Default en test locale shows newer-version copy and technical detail.
        expect(
          find.text('Data was created by a newer version of Hilody'),
          findsOneWidget,
        );
        expect(find.textContaining(newerSchemaMessage), findsOneWidget);

        await tester.tap(find.text('Delete data and start over'));
        await tester.pumpAndSettle();

        // Confirm dialog is open with explicit reset wording.
        expect(find.text('Delete data and start over?'), findsOneWidget);
        expect(
          find.textContaining('settings stored in the database'),
          findsOneWidget,
        );
        expect(
          find.textContaining('installed plugins and skins'),
          findsOneWidget,
        );
        expect(
          find.textContaining(
            'music files on this device will not be affected',
          ),
          findsOneWidget,
        );
        expect(find.byType(KDestructiveButton), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(find.text('Delete data and start over?'), findsNothing);
        expect(restarted, isFalse);
        for (final suffix in const ['', '-wal', '-shm', '-journal']) {
          expect(File('${dbFile.path}$suffix').existsSync(), isTrue);
        }
        expect(validSkinManifest().existsSync(), isTrue);
        expect(validPluginManifest().existsSync(), isTrue);
        expect(validPluginLog().existsSync(), isTrue);
        expect(File('${paths.dataDir.path}/device_id').existsSync(), isTrue);
      },
    );

    for (final (name, files, said) in [
      ('with kept music the dialog says it goes too', ['1.flac'], true),
      (
        'with an empty copies folder the dialog is as before',
        <String>[],
        false,
      ),
    ]) {
      testWidgets(name, (tester) async {
        final offline = Directory('${paths.dataDir.path}/offline')
          ..createSync(recursive: true);
        for (final file in files) {
          File('${offline.path}/$file').createSync();
        }
        await tester.pumpWidget(
          buildStartupErrorApp(
            error: StateError('$newerSchemaMessage (v5, supports v4)'),
            paths: paths,
            settings: null,
            onRestart: () async {},
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete data and start over'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('offline listening will also be deleted'),
          said ? findsOneWidget : findsNothing,
        );
      });
    }

    testWidgets('a linked copies folder keeps its files and says nothing', (
      tester,
    ) async {
      final moved = Directory.systemTemp.createTempSync('moved');
      addTearDown(() => moved.deleteSync(recursive: true));
      File('${moved.path}/1.flac').createSync();
      paths.dataDir.createSync(recursive: true);
      Link('${paths.dataDir.path}/offline').createSync(moved.path);
      await tester.pumpWidget(
        buildStartupErrorApp(
          error: StateError('$newerSchemaMessage (v5, supports v4)'),
          paths: paths,
          settings: null,
          onRestart: () async {},
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Delete data and start over'));
      await tester.pumpAndSettle();
      expect(find.text('Delete data and start over?'), findsOneWidget);
      expect(
        find.textContaining('offline listening will also be deleted'),
        findsNothing,
      );
    });

    test(
      'reset removes the local copies, and only the link to a moved folder',
      () async {
        final offline = Directory('${paths.dataDir.path}/offline');
        File('${offline.path}/1.flac').createSync(recursive: true);
        seedDbAndNeighbors();
        await resetRefusedDatabaseData(paths);
        expect(offline.existsSync(), isFalse);

        final moved = Directory.systemTemp.createTempSync('moved');
        addTearDown(() => moved.deleteSync(recursive: true));
        final kept = File('${moved.path}/2.flac')..createSync();
        Link(offline.path).createSync(moved.path);
        seedDbAndNeighbors();
        await resetRefusedDatabaseData(paths);
        expect(
          FileSystemEntity.typeSync(offline.path, followLinks: false),
          FileSystemEntityType.notFound,
        );
        expect(kept.existsSync(), isTrue);

        // An unplugged drive: the link's target is not there.
        Link(offline.path).createSync('${moved.path}/gone');
        seedDbAndNeighbors();
        await resetRefusedDatabaseData(paths);
        expect(
          FileSystemEntity.typeSync(offline.path, followLinks: false),
          FileSystemEntityType.notFound,
        );
      },
    );

    test('file-backed refused newer DB -> reset -> reopen gets fresh DB without re-initing native lib', () async {
      await writeNewerDatabase();
      seedPackagesAndNeighbors();

      var rawNativeCalls = 0;
      final loadOnce = onceNativeLoader(() async {
        rawNativeCalls++;
        if (rawNativeCalls > 1) {
          throw StateError('Should not initialize flutter_rust_bridge twice');
        }
        return 'rust-test';
      });

      Future<BootstrapResult> runBootstrap() => bootstrap(
        extensions: const [],
        loadNative: loadOnce,
        createPaths: () async => paths,
        openSettings: (p) =>
            JsonSettingsStore.open(File('${p.configDir.path}/settings.json')),
        loadDeviceId: (_) async => 'dev-keep',
        openDatabase: (p) =>
            AppDatabase.file(File('${p.dataDir.path}/$databaseFileName')),
      );

      Object? firstError;
      try {
        await runBootstrap();
      } on Object catch (e) {
        firstError = e;
      }
      expect(firstError, isNotNull);
      expect(
        refusedDatabaseReasonOf(firstError!),
        RefusedDatabaseReason.newerVersion,
      );
      expect(rawNativeCalls, 1);

      // Reset removes refused DB + valid plugin/skin package dirs & logs.
      await resetRefusedDatabaseData(paths);
      expect(dbFile.existsSync(), isFalse);
      expect(validSkinManifest().existsSync(), isFalse);
      expect(
        Directory('${paths.dataDir.path}/skins/$_validSkinId').existsSync(),
        isFalse,
      );
      expect(validPluginManifest().existsSync(), isFalse);
      expect(
        Directory('${paths.dataDir.path}/plugins/$_validPluginId').existsSync(),
        isFalse,
      );
      expect(validPluginLog().existsSync(), isFalse);

      // Reopen with the same onceNativeLoader succeeds with a fresh DB.
      final reopened = await runBootstrap();
      addTearDown(reopened.database.close);

      expect(rawNativeCalls, 1);
      expect(reopened.nativeVersions, 'rust-test');
      expect(
        (await reopened.database
                .customSelect('PRAGMA user_version')
                .getSingle())
            .read<int>('user_version'),
        AppDatabase.currentSchemaVersion,
      );
      expect(
        await reopened.database.select(reopened.database.tracks).get(),
        isEmpty,
      );

      // Files and settings outside the DB are untouched.
      expect(
        File('${paths.dataDir.path}/device_id').readAsStringSync(),
        'dev-keep',
      );
      expect(
        File('${paths.configDir.path}/settings.json').readAsStringSync(),
        _validSettingsJson,
      );
      expect(
        readSetting(reopened.settings, savedAppLanguageSetting),
        AppLanguage.en,
      );
      expect(externalMusicFile().readAsStringSync(), 'audio-bytes');
    });

    testWidgets(
      'confirm in dialog deletes DB files and valid plugin/skin dirs before restarting',
      (tester) async {
        seedDbAndNeighbors();
        var restarted = false;
        var cleanedBeforeRestart = false;

        await tester.pumpWidget(
          buildStartupErrorApp(
            error: StateError(
              '$incompatibleMigrationBaselineMessage (v2 -> v4)',
            ),
            paths: paths,
            settings: null,
            onRestart: () async {
              cleanedBeforeRestart =
                  !dbFile.existsSync() &&
                  !validSkinManifest().existsSync() &&
                  !validPluginManifest().existsSync() &&
                  !validPluginLog().existsSync();
              restarted = true;
            },
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.text('Data is not compatible with this version of Hilody'),
          findsOneWidget,
        );

        await tester.tap(find.text('Delete data and start over'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await pumpUntil(
          tester,
          () => restarted,
          what: 'reset and restart callback',
        );
        await tester.pumpAndSettle();

        expect(restarted, isTrue);
        expect(cleanedBeforeRestart, isTrue);
        for (final suffix in const ['', '-wal', '-shm', '-journal']) {
          expect(File('${dbFile.path}$suffix').existsSync(), isFalse);
        }
        expect(validSkinManifest().existsSync(), isFalse);
        expect(validPluginManifest().existsSync(), isFalse);
        expect(validPluginLog().existsSync(), isFalse);

        // Files and settings outside the DB remain untouched.
        expect(
          File('${paths.dataDir.path}/device_id').readAsStringSync(),
          'dev-keep',
        );
        expect(
          File('${paths.configDir.path}/settings.json').readAsStringSync(),
          _validSettingsJson,
        );
        expect(externalMusicFile().readAsStringSync(), 'audio-bytes');
      },
    );

    test('interrupted reset after DB delete is finished by startup sweepers on next open', () async {
      await writeNewerDatabase();
      seedPackagesAndNeighbors();

      // Simulate crash right after DB deletion, before package cleanup ran.
      await deleteRefusedDatabaseFiles(dbFile);
      expect(validSkinManifest().existsSync(), isTrue);
      expect(validPluginManifest().existsSync(), isTrue);
      expect(validPluginLog().existsSync(), isTrue);

      // Next startup opens a fresh DB and the existing sweepers finish cleanup.
      final fresh = AppDatabase.file(dbFile);
      addTearDown(fresh.close);
      await fresh.openedConnection();

      final pluginSweeper = PluginSweeper(
        PluginRows(fresh),
        PluginFiles(paths.dataDir),
        logs: PluginRunLog.forDataDir(paths.dataDir),
      );
      final skinSweeper = SkinSweeper(
        SkinRows(fresh),
        SkinFiles(paths.dataDir),
      );
      expect(await pluginSweeper.sweep(), 1);
      expect(await skinSweeper.sweep(), 1);

      expect(validPluginManifest().existsSync(), isFalse);
      expect(validPluginLog().existsSync(), isFalse);
      expect(validSkinManifest().existsSync(), isFalse);
      expect(externalMusicFile().existsSync(), isTrue);
      expect(
        File('${paths.configDir.path}/settings.json').existsSync(),
        isTrue,
      );
    });

    testWidgets(
      'symlink at DB path fails preflight, shows inline notice, and leaves siblings and packages untouched',
      (tester) async {
        seedDbAndNeighbors();
        final outside = File('${tmp.path}/outside_target.db')
          ..writeAsStringSync('outside');
        dbFile.deleteSync();
        Link(dbFile.path).createSync(outside.path);
        var restarted = false;

        await tester.pumpWidget(
          buildStartupErrorApp(
            error: StateError(
              '$incompatibleMigrationBaselineMessage (v2 -> v4)',
            ),
            paths: paths,
            settings: null,
            onRestart: () async => restarted = true,
          ),
        );
        await tester.pumpAndSettle();

        await tester.tap(find.text('Delete data and start over'));
        await tester.pumpAndSettle();
        await tester.tap(find.byType(KDestructiveButton));
        await tester.pumpAndSettle();

        expect(restarted, isFalse);
        expect(find.byType(KInlineNotice), findsOneWidget);
        expect(
          find.text(
            'Could not delete the database files. Try again or check file permissions.',
          ),
          findsOneWidget,
        );
        expect(outside.existsSync(), isTrue);
        expect(
          FileSystemEntity.typeSync(dbFile.path, followLinks: false),
          FileSystemEntityType.link,
        );
        expect(File('${dbFile.path}-wal').existsSync(), isTrue);
        expect(validSkinManifest().existsSync(), isTrue);
        expect(validPluginManifest().existsSync(), isTrue);
      },
    );

    testWidgets('copy button copies technical detail to clipboard', (
      tester,
    ) async {
      String? copiedText;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (MethodCall call) async {
          if (call.method == 'Clipboard.setData') {
            copiedText = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(
        () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
          SystemChannels.platform,
          null,
        ),
      );

      const detail = 'Bad state: $newerSchemaMessage (v5 > v4)';
      await tester.pumpWidget(
        HilodyRefusedDbApp(
          reason: RefusedDatabaseReason.newerVersion,
          technicalDetail: detail,
          locale: const Locale('en'),
          onDeleteAndRestart: () async {},
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Copy'));
      await tester.pumpAndSettle();

      expect(copiedText, detail);
      expect(find.text('Technical details copied.'), findsOneWidget);
    });

    testWidgets('delete failure shows inline error notice and stays usable', (
      tester,
    ) async {
      await tester.pumpWidget(
        HilodyRefusedDbApp(
          reason: RefusedDatabaseReason.olderOrIncompatible,
          technicalDetail: oldSchemaMessage,
          locale: const Locale('vi'),
          onDeleteAndRestart: () async =>
              throw const FileSystemException('permission denied'),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Xoá dữ liệu và bắt đầu lại'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(KDestructiveButton));
      await tester.pumpAndSettle();

      expect(find.byType(KInlineNotice), findsOneWidget);
      expect(
        find.text(
          'Không thể xoá các tệp cơ sở dữ liệu. Hãy thử lại hoặc kiểm tra quyền truy cập tệp.',
        ),
        findsOneWidget,
      );
    });

    testWidgets(
      'renders without overflow on narrow mobile (200% text) and desktop',
      (tester) async {
        for (final (size, scale) in [
          (const Size(360, 720), 2.0),
          (const Size(1400, 900), 1.0),
        ]) {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = size;
          addTearDown(tester.view.reset);

          await tester.pumpWidget(
            MediaQuery(
              data: MediaQueryData(
                size: size,
                textScaler: TextScaler.linear(scale),
              ),
              child: HilodyRefusedDbApp(
                reason: RefusedDatabaseReason.newerVersion,
                technicalDetail:
                    'StateError: $newerSchemaMessage (database is v99, this build supports up to v4)',
                locale: const Locale('vi'),
                onDeleteAndRestart: () async {},
              ),
            ),
          );
          await tester.pumpAndSettle();
          expect(
            tester.takeException(),
            isNull,
            reason: 'size=$size scale=$scale',
          );
        }
      },
    );
  });
}
