import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart'
    show ConsumerWidget, ProviderScope, WidgetRef;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/state/music_folders_providers.dart';
import 'package:hilody/src/library/state/scan/music_folder_editor.dart';
import 'package:hilody/src/library/state/scan/music_folder_editor_provider.dart';
import 'package:hilody/src/platform/domain/local_audio_catalog.dart';
import 'package:hilody/src/platform/domain/media_permissions.dart';
import 'package:hilody/src/screens/first_run/ui/first_run_page.dart';
import 'package:hilody/src/screens/first_run/ui/folder_actions.dart';
import 'package:hilody/src/screens/first_run/ui/setup_busy.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/icon_button_finders.dart';
import 'support/first_run_host.dart';

/// Records which paths the editor had to resolve itself: a path that came
/// from the MediaStore sheet is already canonical and is not resolved.
class _ResolvingCatalog extends FakeCatalog {
  _ResolvingCatalog({super.android});

  final resolved = <String>[];

  @override
  Future<String> canonicalize(String path) async {
    resolved.add(path);
    return path;
  }
}

const _ok = MediaPermissionStatus.granted;
const _music = '/storage/emulated/0/Music';

void main() {
  test('baseName falls back to the path for /', () {
    expect(baseName('/'), '/');
    expect(baseName('/a/b/'), 'b');
    expect(baseName('/a/b'), 'b');
  });

  test('English counts use plurals', () {
    final en = lookupAppLocalizations(const Locale('en'));
    expect(en.scanSetupFolderSongs(1), '1 song');
    expect(en.scanSetupFolderSongs(2), '2 songs');
    expect(
      en.scanSetupFoldersHintCount(1),
      'Hilody scans these folders · about 1 song',
    );
    expect(
      lookupAppLocalizations(const Locale('vi')).scanSetupFolderSongs(1),
      '1 bài',
    );
  });

  group('the editor checks a path only when it came from the dialog', () {
    testWidgets('add folder: dialog pick is resolved', (tester) async {
      final catalog = _ResolvingCatalog();
      await pumpFirstRun(tester, catalog: catalog);
      catalog.picks.add('/home/u/Music');
      await tester.tap(find.text('Add folder…'));
      await tester.pumpAndSettle();
      expect(catalog.resolved, ['/home/u/Music']);
      expect(find.text('~/Music'), findsWidgets);
    });

    testWidgets('add folder: picker pick is taken as it is', (tester) async {
      final catalog = _ResolvingCatalog(android: true)
        ..folders = const [AudioFolderSummary(path: _music, audioCount: 10)];
      await pumpFirstRun(
        tester,
        android: true,
        permission: perms(_ok, _ok),
        catalog: catalog,
      );
      await tester.tap(find.text('Add folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Music').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Use this folder'));
      await tester.pumpAndSettle();
      expect(find.text('Internal storage › Music'), findsOneWidget);
      expect(catalog.resolved, isEmpty);
    });

    testWidgets('add exclusion: dialog pick is resolved', (tester) async {
      final catalog = _ResolvingCatalog()..suggestion = '/home/u/Music';
      await pumpFirstRun(tester, catalog: catalog);
      catalog.resolved.clear();
      catalog.picks.add('/home/u/Music/Live');
      await tester.tap(find.text('Add excluded folder…'));
      await tester.pumpAndSettle();
      expect(catalog.resolved, ['/home/u/Music']);
      expect(find.text('~/Music/Live'), findsOneWidget);
    });

    testWidgets('add exclusion: picker pick is taken as it is', (tester) async {
      final catalog = _ResolvingCatalog(android: true)
        ..folders = const [
          AudioFolderSummary(path: _music, audioCount: 10),
          AudioFolderSummary(path: '$_music/Rock', audioCount: 4),
        ];
      final h = await pumpFirstRun(
        tester,
        android: true,
        permission: perms(_ok, _ok),
        catalog: catalog,
      );
      await h.editor.addFolder(_music, fromCatalog: true);
      await tester.pumpAndSettle();
      catalog.resolved.clear();
      await tester.tap(find.text('Add excluded folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rock'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Exclude “Rock”'));
      await tester.pumpAndSettle();
      expect(find.text('Internal storage › Music › Rock'), findsOneWidget);
      expect(catalog.resolved, isEmpty);
    });
  });

  group('with Files (iOS)', () {
    const documents = '/home/u/Documents';

    testWidgets('a removed folder comes back with Add folder', (tester) async {
      final catalog = FakeCatalog(ios: true)..suggestion = documents;
      await pumpFirstRun(tester, catalog: catalog, width: 400);
      expect(find.text('~/Documents'), findsOneWidget);
      await tester.tap(byIconButton('Remove Documents'));
      await tester.pumpAndSettle();
      expect(find.text('~/Documents'), findsNothing);
      catalog.picks.add(documents);
      await tester.tap(find.text('Add folder…'));
      await tester.pumpAndSettle();
      expect(find.text('~/Documents'), findsOneWidget);
      expect(catalog.musicPicks, 1);
    });

    testWidgets('Add excluded folder picks without persisting', (tester) async {
      final catalog = FakeCatalog(ios: true)..suggestion = documents;
      await pumpFirstRun(tester, catalog: catalog, width: 400);
      catalog.picks.add('$documents/Live');
      await tester.tap(find.text('Add excluded folder…'));
      await tester.pumpAndSettle();
      expect(find.text('~/Documents/Live'), findsOneWidget);
      expect(catalog.musicPicks, 0);
      expect(catalog.pickStarts, hasLength(1));
    });
  });

  testWidgets('an unexpected write error shows write-failed, not load-failed', (
    tester,
  ) async {
    final catalog = FakeCatalog(android: true)
      ..folders = const [AudioFolderSummary(path: _music, audioCount: 10)];
    await pumpFirstRun(
      tester,
      android: true,
      permission: perms(_ok, _ok),
      catalog: catalog,
      child: ProviderScope(
        overrides: [
          musicFolderEditorProvider.overrideWithValue(_ThrowingEditor()),
        ],
        child: const FirstRunPage(),
      ),
    );
    await tester.tap(find.text('Add folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Music').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Use this folder'));
    await tester.pump();
    expect(find.text('Could not save that change. Try again.'), findsOneWidget);
    expect(find.text('Could not load this section.'), findsNothing);
    // Picker stays open after a write failure.
    expect(find.text('Use this folder'), findsOneWidget);
  });

  testWidgets('dialog picker failing to open shows a visible error snackbar', (
    tester,
  ) async {
    final catalog = _ThrowingPickerCatalog();
    await pumpFirstRun(tester, catalog: catalog);
    await tester.tap(find.text('Add folder…'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Could not load this section.'), findsOneWidget);
  });

  testWidgets(
    'Android sheet picker failing to open on addMusicFolders shows a visible error snackbar',
    (tester) async {
      final catalog = FakeCatalog(android: true);
      await pumpFirstRun(
        tester,
        android: true,
        permission: perms(_ok, _ok),
        catalog: catalog,
        child: _AndroidSheetHost(
          openSheet: (_, {required kind, required onChosen}) async =>
              throw StateError('sheet failed to open'),
        ),
      );
      await tester.tap(find.text(_AndroidSheetHost.openAdd));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Could not load this section.'), findsOneWidget);
    },
  );

  testWidgets(
    'Android sheet picker failing to open on addExclusions shows a visible error snackbar',
    (tester) async {
      final catalog = FakeCatalog(android: true)
        ..folders = const [AudioFolderSummary(path: _music, audioCount: 10)];
      final h = await pumpFirstRun(
        tester,
        android: true,
        permission: perms(_ok, _ok),
        catalog: catalog,
        child: _AndroidSheetHost(
          openSheet: (_, {required kind, required onChosen}) async =>
              throw StateError('exclude sheet failed to open'),
        ),
      );
      await h.editor.addFolder(_music, fromCatalog: true);
      await tester.pumpAndSettle();
      await tester.tap(find.text(_AndroidSheetHost.openExclude));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('Could not load this section.'), findsOneWidget);
    },
  );

  testWidgets(
    'SetupBusy.whileBusy rejects overlapping reentry before rebuild',
    (tester) async {
      await tester.pumpWidget(const _BusyProbe());
      final state = tester.state<_BusyProbeState>(find.byType(_BusyProbe));
      final first = Completer<void>();
      var calls = 0;

      final f1 = state.whileBusy(() async {
        calls++;
        await first.future;
      });
      // Second call arrives before a frame rebuilds disabled buttons.
      final f2 = state.whileBusy(() async {
        calls++;
      });

      await f2;
      expect(calls, 1);
      expect(state.busy, isTrue);

      first.complete();
      await f1;
      expect(state.busy, isFalse);
    },
  );

  testWidgets(
    'SetupBusy.whileBusy resets busy and accepts a later call after action throws',
    (tester) async {
      await tester.pumpWidget(const _BusyProbe());
      final state = tester.state<_BusyProbeState>(find.byType(_BusyProbe));
      var calls = 0;

      await expectLater(
        state.whileBusy(() async {
          calls++;
          throw StateError('boom');
        }),
        throwsStateError,
      );
      expect(calls, 1);
      expect(state.busy, isFalse);

      await state.whileBusy(() async {
        calls++;
      });
      expect(calls, 2);
      expect(state.busy, isFalse);
    },
  );
}

class _AndroidSheetHost extends ConsumerWidget {
  const _AndroidSheetHost({required this.openSheet});

  static const openAdd = 'open-android-add';
  static const openExclude = 'open-android-exclude';

  final FolderSheetOpener openSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.watch(musicFoldersProvider);
    return Scaffold(
      body: Column(
        children: [
          TextButton(
            onPressed: () =>
                addMusicFolders(context, ref, openSheet: openSheet),
            child: const Text(openAdd),
          ),
          TextButton(
            onPressed: () => addExclusions(context, ref, openSheet: openSheet),
            child: const Text(openExclude),
          ),
        ],
      ),
    );
  }
}

class _ThrowingPickerCatalog extends FakeCatalog {
  @override
  Future<String?> pickMusicFolder({String? initialDirectory}) async =>
      throw StateError('picker channel failed');
}

class _BusyProbe extends StatefulWidget {
  const _BusyProbe();

  @override
  State<_BusyProbe> createState() => _BusyProbeState();
}

class _BusyProbeState extends State<_BusyProbe> with SetupBusy<_BusyProbe> {
  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class _ThrowingEditor implements MusicFolderEditor {
  @override
  Future<AddFolderResult> addFolder(
    String rawPath, {
    bool fromCatalog = false,
  }) async => throw StateError('disk full');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
