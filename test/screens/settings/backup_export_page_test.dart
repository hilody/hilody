import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/backup/domain/backup_format.dart';
import 'package:hilody/src/backup/state/backup_export_provider.dart';
import 'package:hilody/src/backup/state/backup_work_provider.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../database/support/test_db.dart';
import '../../support/async_settle.dart';
import '../../support/fake_document_picker.dart';
import '../../support/test_app_paths.dart';
import 'support/settings_host.dart';

const _counts = BackupCounts(
  playlists: 24,
  favorites: 312,
  savedItems: 18,
  libraryTracks: 46,
  plays: 8412,
);

/// An export that stays in the state the test puts it in.
class _Export extends BackupExportNotifier {
  _Export(this.first);

  final BackupExportState first;
  int cancels = 0;

  @override
  BackupExportState build() => first;

  Set<BackupChoice>? started;

  @override
  Future<void> start(
    Set<BackupChoice> choices, {
    required DocumentFilter filter,
    required Future<bool> Function(String name) confirmReplace,
  }) async => started = choices;

  @override
  void cancel() => cancels++;

  void show(BackupExportState next) => state = next;
}

class _Importing extends BackupWorkNotifier {
  @override
  BackupWork? build() => BackupWork.import;
}

Future<void> _open(
  WidgetTester tester,
  _Export export, {
  Locale locale = const Locale('en'),
  double width = 400,
  double scale = 1,
  Future<BackupCounts> Function()? counts,
}) async {
  // A spinner never settles.
  final running = export.first is BackupExportRunning;
  await pumpSettings(
    tester,
    location: SettingsPaths.dataExport,
    size: Size(width, 2800),
    textScale: scale,
    locale: locale,
    scaffold: true,
    settle: !running,
    overrides: [
      backupExportProvider.overrideWith(() => export),
      backupCountsProvider.overrideWith(
        (ref) => counts?.call() ?? Future.value(_counts),
      ),
    ],
  );
  if (running) await tester.pump(const Duration(seconds: 1));
}

FilledButton _button(WidgetTester tester) =>
    tester.widget(find.byType(FilledButton));

void main() {
  final en = lookupAppLocalizations(const Locale('en'));

  testWidgets('the form shows every box, all picked', (tester) async {
    final export = _Export(const BackupExportIdle());
    await _open(tester, export);
    expect(
      find.text(en.settingsBackupPlaylistsCount(24, 312, 18, 46)),
      findsOneWidget,
    );
    expect(find.text('8,412 plays'), findsOneWidget);
    expect(find.text(en.settingsBackupEditsDesc), findsOneWidget);
    expect(find.textContaining(en.settingsBackupContents), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    expect(export.started, {
      BackupChoice.playlists,
      BackupChoice.history,
      BackupChoice.edits,
      BackupChoice.settings,
    });
    expect(find.text(en.settingsBackupSettingsDesc), findsOneWidget);
  });

  for (final (width, fills) in [(400.0, true), (1280.0, false)]) {
    testWidgets('the export button at width $width', (tester) async {
      await _open(tester, _Export(const BackupExportIdle()), width: width);
      final button = tester.getSize(find.byType(FilledButton)).width;
      final column = tester.getSize(find.byType(SetupSection)).width;
      expect(button, fills ? column : lessThan(column / 2));
    });
  }

  testWidgets('the boxes are the choice rows of one card', (tester) async {
    await _open(tester, _Export(const BackupExportIdle()));
    final rows = find.descendant(
      of: find.byType(SetupChoices),
      matching: find.byType(SelectionRow),
    );
    expect(rows, findsNWidgets(4));
    expect(KRowEdgesScope.maybeOf(tester.element(rows.first)), KRowEdges.card);
  });

  testWidgets('the settings box says what comes with it', (tester) async {
    await _open(tester, _Export(const BackupExportIdle()));
    final sentence = find.textContaining(en.settingsBackupSettingsContents);
    expect(sentence, findsOneWidget);
    await tester.tap(
      find.widgetWithText(SelectionRow, en.settingsBackupSettings),
    );
    await tester.pump();
    expect(sentence, findsNothing);
    expect(find.textContaining(en.settingsBackupContents), findsOneWidget);
  });

  testWidgets('a running import locks the button and says why', (tester) async {
    await pumpSettings(
      tester,
      location: SettingsPaths.dataExport,
      size: const Size(400, 2800),
      scaffold: true,
      overrides: [
        backupWorkProvider.overrideWith(_Importing.new),
        backupCountsProvider.overrideWith((ref) async => _counts),
      ],
    );
    expect(_button(tester).onPressed, isNull);
    // Part of the note, in its small text.
    expect(
      find.textContaining(
        '${en.settingsBackupNoAudio} ${en.settingsBackupWaitImport}',
      ),
      findsOneWidget,
    );
  });

  testWidgets('nothing picked locks the button', (tester) async {
    await _open(tester, _Export(const BackupExportIdle()));
    await tester.tap(find.text(en.settingsBackupPlaylists));
    await tester.tap(find.text(en.settingsBackupHistory));
    await tester.tap(find.text(en.settingsBackupEdits));
    await tester.tap(
      find.widgetWithText(SelectionRow, en.settingsBackupSettings),
    );
    await tester.pump();
    expect(_button(tester).onPressed, isNull);
    expect(find.textContaining(en.settingsBackupContents), findsNothing);
  });

  testWidgets('a cancel is offered until the copy begins', (tester) async {
    final export = _Export(const BackupExportRunning(cancellable: true));
    await _open(tester, export);
    await tester.tap(find.text(en.settingsBackupCancel));
    expect(export.cancels, 1);
    export.show(const BackupExportRunning(cancellable: false));
    await tester.pump();
    expect(find.text(en.settingsBackupCancel), findsNothing);
  });

  testWidgets('the cancel button sits beside the progress', (tester) async {
    await _open(tester, _Export(const BackupExportRunning(cancellable: true)));
    final bar = tester.getRect(find.byType(KProgressBar));
    final cancel = tester.getRect(find.byType(TextButton));
    expect(cancel.left, greaterThanOrEqualTo(bar.right));
    expect(cancel.top, lessThan(bar.bottom));
  });

  testWidgets('a cancelled export says that nothing was saved', (tester) async {
    final export = _Export(const BackupExportRunning(cancellable: true));
    await _open(tester, export);
    export.show(const BackupExportIdle());
    await tester.pumpAndSettle();
    expect(find.text(en.settingsBackupCancelled), findsOneWidget);
  });

  for (final (error, message) in [
    (BackupExportError.failed, en.settingsBackupError),
    (BackupExportError.write, en.settingsBackupWriteError),
    (BackupExportError.noSpace, en.settingsBackupSpaceError),
    (BackupExportError.broken, en.settingsBackupBrokenError('old.zip')),
    (BackupExportError.tooLarge, en.settingsBackupTooLargeError),
  ]) {
    testWidgets('a ${error.name} export says why, above the form', (
      tester,
    ) async {
      await _open(tester, _Export(BackupExportFailed(error, file: 'old.zip')));
      expect(find.text(message), findsOneWidget);
      expect(find.text(en.settingsBackupStart), findsOneWidget);
    });
  }

  testWidgets('a saved export names the file', (tester) async {
    await _open(tester, _Export(const BackupExportSaved('a.zip', 2048)));
    expect(find.text(en.settingsBackupSaved), findsOneWidget);
    expect(find.textContaining('a.zip · '), findsOneWidget);
    expect(find.textContaining('left out'), findsNothing);
  });

  testWidgets('a saved export says how much was left out', (tester) async {
    await _open(
      tester,
      _Export(const BackupExportSaved('a.zip', 2048, dropped: 3)),
    );
    expect(find.textContaining(en.settingsBackupDropped(3)), findsOneWidget);
  });

  const states = <BackupExportState>[
    BackupExportIdle(),
    BackupExportRunning(cancellable: true),
    BackupExportSaved('hilody-backup-2026-12-25.zip', 3565158),
    BackupExportFailed(BackupExportError.failed),
    BackupExportFailed(BackupExportError.write),
    BackupExportFailed(BackupExportError.noSpace),
    BackupExportFailed(
      BackupExportError.broken,
      file: 'hilody-backup-2026-12-25.zip',
    ),
    BackupExportFailed(BackupExportError.tooLarge),
  ];
  for (final locale in ['en', 'vi']) {
    for (final (i, state) in states.indexed) {
      testWidgets('state $i fits at 200 % text in $locale', (tester) async {
        await _open(
          tester,
          _Export(state),
          width: 360,
          scale: 2,
          locale: Locale(locale),
        );
        expect(
          find.text(
            lookupAppLocalizations(Locale(locale)).settingsBackupExport,
          ),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
      });
    }
    testWidgets('unread counts fit at 200 % text in $locale', (tester) async {
      await _open(
        tester,
        _Export(const BackupExportIdle()),
        width: 360,
        scale: 2,
        locale: Locale(locale),
        counts: () async => throw StateError('no database'),
      );
      expect(
        find.text(
          lookupAppLocalizations(Locale(locale)).settingsBackupCountFailed,
        ),
        findsNWidgets(2),
      );
      expect(tester.takeException(), isNull);
    });
  }

  for (final (name, state, shown) in [
    ('form', const BackupExportIdle(), en.settingsBackupStart),
    (
      'running',
      const BackupExportRunning(cancellable: true),
      en.settingsBackupCancel,
    ),
    (
      'failed',
      const BackupExportFailed(BackupExportError.failed),
      en.settingsBackupError,
    ),
  ]) {
    testWidgets('the $name state fits a desktop window', (tester) async {
      await _open(tester, _Export(state), width: 1280);
      expect(find.text(shown), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('an old failure is gone when the page is opened again', (
    tester,
  ) async {
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.dataExport,
      size: const Size(400, 2800),
      scaffold: true,
      overrides: [
        backupExportProvider.overrideWith(
          () => _Export(const BackupExportFailed(BackupExportError.write)),
        ),
        backupCountsProvider.overrideWith((ref) async => _counts),
      ],
    );
    expect(find.text(en.settingsBackupWriteError), findsOneWidget);
    h.router.go('/');
    await tester.pumpAndSettle();
    h.router.go(SettingsPaths.dataExport);
    await tester.pumpAndSettle();
    expect(find.text(en.settingsBackupStart), findsOneWidget);
    expect(find.text(en.settingsBackupWriteError), findsNothing);
  });

  testWidgets('leaving the page during the save dialog breaks nothing', (
    tester,
  ) async {
    final db = openTestDb();
    addTearDown(db.close);
    final dialog = Completer<SaveTarget?>();
    var dialogs = 0;
    final picker = FakeDocumentPicker()
      ..onCreate = (_, _) async => ++dialogs == 1 ? dialog.future : null;
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.dataExport,
      size: const Size(400, 2800),
      scaffold: true,
      overrides: <Override>[
        backupCountsProvider.overrideWith((ref) async => _counts),
        appDatabaseProvider.overrideWithValue(db),
        appPathsProvider.overrideWithValue(
          TestAppPaths.under(Directory('/nonexistent'), create: false),
        ),
        documentPickerProvider.overrideWithValue(picker),
      ],
    );
    await tester.tap(find.byType(FilledButton));
    h.router.go('/');
    await tester.pumpAndSettle();
    // A file is there already: the page that would ask is gone.
    dialog.complete(const SaveTarget(name: 'a.zip', handle: 'a', exists: true));
    // The export has ended once a second one gets as far as its own dialog;
    // the state seen just before is what the first one left.
    BackupExportState? ended;
    await pumpUntil(tester, () {
      final before = h.container.read(backupExportProvider);
      unawaited(
        h.container
            .read(backupExportProvider.notifier)
            .start(
              {BackupChoice.history},
              filter: const DocumentFilter(label: 'ZIP', extensions: ['zip']),
              confirmReplace: (_) async => false,
            ),
      );
      if (dialogs == 2) ended = before;
      return dialogs == 2;
    }, what: 'the first export to end');
    expect(tester.takeException(), isNull);
    expect(ended, isA<BackupExportIdle>());
  });
}
