import 'package:hilody/src/foundation/undo_break.dart';

import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/backup/domain/backup_extras.dart';
import 'package:hilody/src/backup/domain/backup_format.dart';
import 'package:hilody/src/backup/domain/backup_import.dart';
import 'package:hilody/src/backup/state/backup_import_provider.dart';
import 'package:hilody/src/backup/state/backup_work_provider.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/platform/domain/document_picker.dart';
import 'package:hilody/src/platform/state/document_picker_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/fake_document_picker.dart';
import '../../support/test_app_paths.dart';
import 'support/data_page_fakes.dart';
import 'support/settings_host.dart';

const _summary = BackupSummary(
  rows: {BackupPart.playlists: 25, BackupPart.plays: 8412},
  favorites: 312,
  userPlaylists: 24,
  dropped: 0,
  choices: {BackupChoice.playlists, BackupChoice.history},
  createdAt: 1766646000000,
  appVersion: '1',
);

const _withEdits = BackupSummary(
  rows: {BackupPart.playlists: 2},
  favorites: 0,
  userPlaylists: 2,
  dropped: 3,
  choices: {BackupChoice.playlists, BackupChoice.edits},
  createdAt: null,
  appVersion: null,
);

const _withGuides = BackupSummary(
  rows: {
    BackupPart.settings: 2,
    BackupPart.customCovers: 12,
    BackupPart.aiGuides: 3,
  },
  favorites: 0,
  dropped: 0,
  choices: {BackupChoice.edits, BackupChoice.settings},
  createdAt: null,
  appVersion: null,
  editedSongs: 46,
  guideLines: [
    {'key': 'ai.instructions', 'value': 'Answer\u202E briefly'},
    {
      'key': 'ai.prompts',
      'value': [
        {'label': 'Night', 'body': 'Ten songs before sleep'},
        {'key': 'explain_lyrics', 'body': 'Say it shortly', 'edited': true},
      ],
    },
    {
      'name': 'Tidy',
      'description': 'Playlists',
      'instructions': 'Find the doubles',
      'tools_json': '["play_tracks"]',
    },
  ],
);

const _extras = BackupExtras(
  covers: 2,
  settings: 5,
  coversWaiting: 12,
  coversNoPlaylist: 3,
  failed: {BackupExtraPart.settings, BackupExtraPart.guides},
  toAdd: BackupToAdd(
    accounts: BackupNames(['Home', 'Work']),
    plugins: BackupNames(['A', 'B', 'C', 'D', 'E'], 995),
    readingPlugin: BackupNames(['Reader']),
    translationService: BackupNames(['Translator']),
  ),
);

BackupImportReady _ready({
  BackupSummary summary = _summary,
  bool failed = false,
}) => BackupImportReady(
  copy: File('/nonexistent/x.zip'),
  name: 'hilody-backup-2026-12-25.zip',
  bytes: 3565158,
  summary: summary,
  failed: failed,
);

BackupImportFinished _finished(
  BackupImportStatus status, {
  int waiting = 0,
  BackupImportCounts counts = const BackupImportCounts(),
  BackupSummary summary = _summary,
}) => BackupImportFinished(
  BackupImportResult(status, counts: counts, waiting: waiting),
  summary,
);

/// An import that stays in the state the test puts it in.
class _Import extends BackupImportNotifier {
  _Import(this.first);

  final BackupImportState first;
  int runs = 0;
  ({bool settings, bool guides})? took;

  @override
  BackupImportState build() => first;

  @override
  Future<void> run({bool useSettings = true, bool useGuides = false}) async {
    runs++;
    took = (settings: useSettings, guides: useGuides);
  }

  @override
  void discard() {
    if (ref.mounted && state is! BackupImportRunning) {
      state = const BackupImportIdle();
    }
  }

  void show(BackupImportState next) => state = next;
}

class _Busy extends BackupWorkNotifier {
  @override
  BackupWork? build() => BackupWork.export;
}

Future<SettingsHarness> _open(
  WidgetTester tester,
  _Import import, {
  Locale locale = const Locale('en'),
  double width = 400,
  double scale = 1,
  bool exporting = false,
}) async {
  // A spinner never settles.
  final moving =
      import.first is BackupImportReading ||
      import.first is BackupImportRunning;
  final h = await pumpSettings(
    tester,
    location: SettingsPaths.dataImport,
    size: Size(width, 2800),
    textScale: scale,
    locale: locale,
    scaffold: true,
    settle: !moving,
    overrides: [
      // The data page lies under this one.
      ...dataPageOverrides(AllData()),
      backupImportProvider.overrideWith(() => import),
      if (exporting) backupWorkProvider.overrideWith(_Busy.new),
    ],
  );
  if (moving) await tester.pump(const Duration(seconds: 1));
  return h;
}

void main() {
  // The tests once per break, so that no break hides another: group `break 0`
  // is the control and must stay green.
  for (final number in const [0, 14, 19, 52, 53, 191]) {
    group('break $number:', () {
      setUp(() => undoBreak = number);
      tearDown(() => undoBreak = 0);
      _tests();
    });
  }
}

void _tests() {
  final en = lookupAppLocalizations(const Locale('en'));

  testWidgets('the summary shows what is in the file', (tester) async {
    final import = _Import(_ready());
    await _open(tester, import);
    expect(find.text('hilody-backup-2026-12-25.zip'), findsOneWidget);
    // Favorites is one of the 25 playlist lines.
    expect(find.text('24'), findsOneWidget);
    expect(find.text('312'), findsOneWidget);
    expect(find.text('8,412'), findsOneWidget);
    // A screen reader hears that the file was read.
    expect(
      find.ancestor(
        of: find.text('hilody-backup-2026-12-25.zip'),
        matching: find.byWidgetPredicate(
          (w) => w is Semantics && (w.properties.liveRegion ?? false),
        ),
      ),
      findsOneWidget,
    );
    // Nothing to choose: the file has no settings and no guides.
    expect(find.text(en.settingsImportChooseMore), findsNothing);
    expect(import.runs, 0);
    await tester.tap(find.text(en.settingsImportStart));
    expect(import.runs, 1);
  });

  testWidgets('what is not in the file has no row', (tester) async {
    await _open(tester, _Import(_ready(summary: _withEdits)));
    expect(find.text(en.settingsImportPlaylists), findsOneWidget);
    expect(find.text(en.settingsImportFavorites), findsNothing);
    expect(find.text(en.settingsImportPlays), findsNothing);
  });

  testWidgets('the boxes: settings on, AI guides off', (tester) async {
    final import = _Import(_ready(summary: _withGuides));
    await _open(tester, import);
    expect(find.text(en.settingsImportEditedSongs), findsOneWidget);
    expect(find.text('46'), findsOneWidget);
    expect(find.text(en.settingsImportCovers), findsOneWidget);
    expect(find.text('12'), findsOneWidget);
    expect(
      find.textContaining(en.settingsImportGuidesInstructions),
      findsOneWidget,
    );
    await tester.tap(find.text(en.settingsImportStart));
    expect(import.took, (settings: true, guides: false));
    await tester.tap(find.text(en.settingsImportUseSettings));
    await tester.tap(find.text(en.settingsImportGuides));
    await tester.pump();
    await tester.tap(find.text(en.settingsImportStart));
    expect(import.took, (settings: false, guides: true));
  });

  testWidgets('the guides can be read before they are imported', (
    tester,
  ) async {
    final import = _Import(_ready(summary: _withGuides));
    await _open(tester, import, width: 360, scale: 2);
    await tester.ensureVisible(find.text(en.settingsImportView));
    await tester.tap(find.text(en.settingsImportView));
    await tester.pumpAndSettle();
    for (final text in [
      'Answer briefly',
      'Ten songs before sleep',
      'Find the doubles',
    ]) {
      expect(find.textContaining(text), findsOneWidget, reason: text);
    }
    expect(find.textContaining('\u202E'), findsNothing);
    // A built-in prompt by its name, and the tools a skill may use.
    expect(
      find.textContaining(
        en.settingsImportViewPrompt(en.aiSetTemplateExplainLyricsLabel),
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(
        en.settingsImportViewSkillTools(en.aiChatToolPlayTracks),
      ),
      findsOneWidget,
    );
    expect(import.runs, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the result names what failed and what to add', (tester) async {
    await _open(
      tester,
      _Import(
        const BackupImportFinished(
          BackupImportResult(BackupImportStatus.done, waiting: 318),
          _withGuides,
          _extras,
        ),
      ),
    );
    expect(find.text(en.settingsImportPartial), findsOneWidget);
    expect(
      find.textContaining(
        en.settingsImportFailedParts(
          '${en.settingsImportPartSettings}, ${en.settingsImportPartGuides}',
        ),
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining(en.settingsImportCoversWaiting(12)),
      findsOneWidget,
    );
    // Pictures do not wait, so the file is not done with the waiting lines.
    expect(find.text(en.settingsImportPendingKeepFile), findsNothing);
    expect(find.text(en.settingsImportPendingDesc), findsOneWidget);
    expect(
      find.textContaining(en.settingsImportToAddAccounts('"Home", "Work"')),
      findsOneWidget,
    );
    expect(
      find.textContaining(en.settingsImportToAddTranslation('"Translator"')),
      findsOneWidget,
    );
    expect(find.text(en.settingsImportCoversNoPlaylist(3)), findsOneWidget);
    expect(
      find.textContaining(
        en.settingsImportMoreNames('"A", "B", "C", "D", "E"', 995),
      ),
      findsOneWidget,
    );
  });

  testWidgets('edits alone are named', (tester) async {
    await _open(
      tester,
      _Import(
        _finished(
          BackupImportStatus.done,
          counts: const BackupImportCounts(songSettings: 3),
        ),
      ),
    );
    expect(find.text(en.settingsImportDoneEdits), findsOneWidget);
  });

  testWidgets('settings alone are not nothing new', (tester) async {
    await _open(
      tester,
      _Import(
        const BackupImportFinished(
          BackupImportResult(BackupImportStatus.nothingNew),
          _summary,
          BackupExtras(settings: 1),
        ),
      ),
    );
    expect(find.text(en.settingsImportDone), findsOneWidget);
    expect(find.text(en.settingsImportDoneSettings), findsOneWidget);
  });

  testWidgets('a running export locks the button', (tester) async {
    await _open(tester, _Import(_ready()), exporting: true);
    expect(
      tester.widget<FilledButton>(find.byType(FilledButton)).onPressed,
      isNull,
    );
    expect(find.textContaining(en.settingsImportWaitExport), findsOneWidget);
  });

  testWidgets('a failed import says that nothing changed', (tester) async {
    await _open(tester, _Import(_ready(failed: true)));
    expect(find.text(en.settingsImportFailed), findsOneWidget);
    expect(find.text(en.settingsImportStart), findsOneWidget);
  });

  testWidgets('a running import cannot be cancelled', (tester) async {
    await _open(tester, _Import(const BackupImportRunning()));
    expect(find.text(en.settingsImportRunning), findsOneWidget);
    expect(find.byType(KProgressBar), findsOneWidget);
    expect(find.byType(TextButton), findsNothing);
  });

  testWidgets('cancel while reading leaves the page', (tester) async {
    final import = _Import(const BackupImportReading('a.zip'));
    final h = await _open(tester, import);
    await tester.tap(find.text(en.settingsBackupCancel));
    await tester.pumpAndSettle();
    expect(
      h.router.routerDelegate.currentConfiguration.uri.path,
      SettingsPaths.data,
    );
    expect(import.state, isA<BackupImportIdle>());
  });

  for (final (error, title, message) in [
    (
      BackupFileError.damaged,
      en.settingsImportDamagedTitle,
      en.settingsImportDamaged,
    ),
    (
      BackupFileError.newer,
      en.settingsImportNewerTitle,
      en.settingsImportNewer,
    ),
    (
      BackupFileError.tooLarge,
      en.settingsImportTooLargeTitle,
      en.settingsImportTooLarge,
    ),
    (
      BackupFileError.unreadable,
      en.settingsImportUnreadableTitle,
      en.settingsImportUnreadable,
    ),
    (
      BackupFileError.notBackup,
      en.settingsImportNotBackupTitle,
      en.settingsImportNotBackup,
    ),
    (
      BackupFileError.noDialog,
      en.settingsImportNoDialogTitle,
      en.settingsImportNoDialog,
    ),
  ]) {
    testWidgets('a ${error.name} file says why', (tester) async {
      await _open(tester, _Import(BackupImportRejected(error)));
      expect(find.text(title), findsOneWidget);
      expect(find.text(message), findsOneWidget);
      expect(find.text(en.settingsImportChooseOther), findsOneWidget);
    });
  }

  testWidgets('a finished import counts what came in', (tester) async {
    // Some of the file was here already, some found no song.
    await _open(
      tester,
      _Import(
        _finished(
          BackupImportStatus.done,
          waiting: 9,
          counts: const BackupImportCounts(
            playlists: 2,
            playlistEntries: 400,
            favorites: 300,
            plays: 8000,
          ),
        ),
      ),
    );
    expect(find.text(en.settingsImportDone), findsOneWidget);
    expect(
      find.text(
        [
          // What came in, not what the file holds.
          en.settingsImportDonePlaylists(2),
          en.settingsImportDoneFavorites(300),
          en.settingsImportDonePlays(8000),
        ].join(', '),
      ),
      findsOneWidget,
    );
  });

  for (final status in [
    BackupImportStatus.done,
    BackupImportStatus.nothingNew,
    BackupImportStatus.partial,
  ]) {
    testWidgets('a ${status.name} import says what found no song', (
      tester,
    ) async {
      await _open(tester, _Import(_finished(status, waiting: 318)));
      expect(find.text(en.settingsImportPending(318)), findsOneWidget);
      expect(find.text(en.settingsImportPendingKeepFile), findsOneWidget);
      // The numbers of the file are not what is on the device now.
      expect(find.textContaining('312'), findsNothing);
      expect(find.text(en.settingsImportNothingDesc), findsNothing);
    });
  }

  testWidgets('nothing new says so', (tester) async {
    await _open(tester, _Import(_finished(BackupImportStatus.nothingNew)));
    expect(find.text(en.settingsImportNothing), findsOneWidget);
    expect(find.text(en.settingsImportNothingDesc), findsOneWidget);
    expect(find.text(en.settingsImportPendingKeepFile), findsNothing);
  });

  testWidgets('a partial import asks for the file again', (tester) async {
    await _open(tester, _Import(_finished(BackupImportStatus.partial)));
    expect(find.text(en.settingsImportPartial), findsOneWidget);
    expect(find.text(en.settingsImportPartialDesc), findsOneWidget);
  });

  testWidgets('lines left out are said', (tester) async {
    await _open(
      tester,
      _Import(_finished(BackupImportStatus.done, summary: _withEdits)),
    );
    expect(find.text(en.settingsImportInvalid(3)), findsOneWidget);
  });

  final states = <BackupImportState>[
    const BackupImportReading('hilody-backup-2026-12-25.zip'),
    for (final error in BackupFileError.values) BackupImportRejected(error),
    _ready(),
    _ready(summary: _withEdits, failed: true),
    const BackupImportRunning(),
    _finished(BackupImportStatus.done),
    _finished(BackupImportStatus.nothingNew, waiting: 318),
    _finished(BackupImportStatus.partial, waiting: 318, summary: _withEdits),
    _ready(summary: _withGuides),
    const BackupImportFinished(
      BackupImportResult(BackupImportStatus.partial, waiting: 318),
      _withGuides,
      _extras,
    ),
  ];
  for (final locale in ['en', 'vi']) {
    for (final (width, scale) in [(360.0, 2.0), (1400.0, 1.0), (1400.0, 2.0)]) {
      for (final (i, state) in states.indexed) {
        testWidgets('state $i fits $width x$scale in $locale', (tester) async {
          await _open(
            tester,
            _Import(state),
            width: width,
            scale: scale,
            locale: Locale(locale),
          );
          expect(
            find.text(lookupAppLocalizations(Locale(locale)).settingsImport),
            findsOneWidget,
          );
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  testWidgets('a running import is still there after leaving', (tester) async {
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.data,
      size: const Size(400, 2800),
      scaffold: true,
      settle: false,
      overrides: [
        ...dataPageOverrides(AllData()),
        backupImportProvider.overrideWith(
          () => _Import(const BackupImportRunning()),
        ),
      ],
    );
    await tester.pump(const Duration(seconds: 1));
    for (var visit = 0; visit < 2; visit++) {
      // No dialog: the picker of the host is not stubbed.
      await tester.tap(find.text(en.settingsImport));
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text(en.settingsImportRunning), findsOneWidget);
      h.router.pop();
      await tester.pump(const Duration(seconds: 1));
      await tester.pump(const Duration(seconds: 1));
    }
  });

  testWidgets('the direct address without a file shows the data page', (
    tester,
  ) async {
    final h = await _open(tester, _Import(const BackupImportIdle()));
    expect(
      h.router.routerDelegate.currentConfiguration.uri.path,
      SettingsPaths.data,
    );
  });

  testWidgets('a page whose file is dropped under it leaves', (tester) async {
    final import = _Import(_ready());
    final h = await _open(tester, import);
    import.discard();
    await tester.pumpAndSettle();
    expect(
      h.router.routerDelegate.currentConfiguration.uri.path,
      SettingsPaths.data,
    );
  });

  testWidgets('leaving during the file dialog forgets the file', (
    tester,
  ) async {
    final dialog = Completer<PickedDocument?>();
    final picker = FakeDocumentPicker()
      ..onOpen = ((_) => dialog.future)
      // The read may or may not begin before the file is forgotten.
      ..onReadFile = (_, _, _) async => const Err(DocumentError.unreadable);
    final h = await pumpSettings(
      tester,
      location: SettingsPaths.data,
      size: const Size(400, 2800),
      scaffold: true,
      overrides: [
        ...dataPageOverrides(AllData()),
        appPathsProvider.overrideWithValue(
          TestAppPaths.under(Directory('/nonexistent'), create: false),
        ),
        documentPickerProvider.overrideWithValue(picker),
      ],
    );
    await tester.tap(find.text(en.settingsImport));
    await tester.pump();
    h.router.go('/');
    await tester.pumpAndSettle();
    dialog.complete(const PickedDocument(name: 'a.zip', handle: 'a'));
    await tester.pumpAndSettle();
    expect(h.container.read(backupImportProvider), isA<BackupImportIdle>());
    expect(tester.takeException(), isNull);
    expect(h.router.routerDelegate.currentConfiguration.uri.path, '/');
  });
}
