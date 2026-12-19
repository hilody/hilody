import 'dart:io';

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
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/screens/settings/state/appearance_settings.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../support/async_settle.dart';
import '../support/memory_settings_store.dart';
import '../support/test_app_paths.dart';

void main() {
  late Directory tmp;
  late TestAppPaths paths;
  late File dbFile;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('hilody_refused_db_');
    paths = TestAppPaths.under(tmp);
    dbFile = File('${paths.dataDir.path}/$databaseFileName');
  });

  tearDown(() => tmp.deleteSync(recursive: true));

  void seedDbAndNeighbors() {
    for (final suffix in const ['', '-wal', '-shm', '-journal']) {
      File('${dbFile.path}$suffix').writeAsStringSync('db$suffix');
    }
    File('${paths.dataDir.path}/device_id').writeAsStringSync('dev-keep');
    File('${paths.configDir.path}/settings.json').writeAsStringSync('{}');
    File('${paths.dataDir.path}/skins/s1/skin.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{}');
    File('${paths.dataDir.path}/plugins/p1/plugin.json')
      ..createSync(recursive: true)
      ..writeAsStringSync('{}');
  }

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

    test('deletes only Hilody DB files and never follows symlinks or deletes neighbors', () async {
      seedDbAndNeighbors();
      final outside = File('${tmp.path}/outside_secret.db')
        ..writeAsStringSync('keep');
      // Replace -wal with a symlink to outside file: must not follow or delete target.
      File('${dbFile.path}-wal').deleteSync();
      final walLink = Link('${dbFile.path}-wal')..createSync(outside.path);

      await deleteRefusedDatabaseFiles(dbFile);

      expect(dbFile.existsSync(), isFalse);
      expect(File('${dbFile.path}-shm').existsSync(), isFalse);
      expect(File('${dbFile.path}-journal').existsSync(), isFalse);
      // Symlink and its external target are untouched.
      expect(outside.existsSync(), isTrue);
      expect(
        FileSystemEntity.typeSync(walLink.path, followLinks: false),
        FileSystemEntityType.link,
      );
      // Neighbors are untouched.
      expect(File('${paths.dataDir.path}/device_id').existsSync(), isTrue);
      expect(
        File('${paths.configDir.path}/settings.json').existsSync(),
        isTrue,
      );
      expect(
        File('${paths.dataDir.path}/skins/s1/skin.json').existsSync(),
        isTrue,
      );
      expect(
        File('${paths.dataDir.path}/plugins/p1/plugin.json').existsSync(),
        isTrue,
      );
    });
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

        // Confirm dialog is open with destructive confirm button and cancel button.
        expect(find.text('Delete data and start over?'), findsOneWidget);
        expect(find.byType(KDestructiveButton), findsOneWidget);

        await tester.tap(find.text('Cancel'));
        await tester.pumpAndSettle();

        expect(find.text('Delete data and start over?'), findsNothing);
        expect(restarted, isFalse);
        for (final suffix in const ['', '-wal', '-shm', '-journal']) {
          expect(File('${dbFile.path}$suffix').existsSync(), isTrue);
        }
        expect(File('${paths.dataDir.path}/device_id').existsSync(), isTrue);
      },
    );

    testWidgets(
      'confirm in dialog deletes only DB files and restarts startup',
      (tester) async {
        seedDbAndNeighbors();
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

        expect(
          find.text('Data is not compatible with this version of Hilody'),
          findsOneWidget,
        );

        await tester.tap(find.text('Delete data and start over'));
        await tester.pumpAndSettle();

        await tester.tap(find.byType(KDestructiveButton));
        await pumpUntil(tester, () => restarted, what: 'delete and restart');
        await tester.pumpAndSettle();

        expect(restarted, isTrue);
        for (final suffix in const ['', '-wal', '-shm', '-journal']) {
          expect(File('${dbFile.path}$suffix').existsSync(), isFalse);
        }
        // Non-DB files and folders remain intact.
        expect(File('${paths.dataDir.path}/device_id').existsSync(), isTrue);
        expect(
          File('${paths.configDir.path}/settings.json').existsSync(),
          isTrue,
        );
        expect(
          File('${paths.dataDir.path}/skins/s1/skin.json').existsSync(),
          isTrue,
        );
        expect(
          File('${paths.dataDir.path}/plugins/p1/plugin.json').existsSync(),
          isTrue,
        );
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
