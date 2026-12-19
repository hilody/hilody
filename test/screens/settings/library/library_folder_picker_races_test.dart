import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart'
    show AsyncValueExtensions;
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/folder_exclusion_repository.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:hilody/src/library/state/folder_exclusion_providers.dart';
import 'package:hilody/src/library/state/music_folders_providers.dart';
import 'package:hilody/src/library/state/scan/folder_candidates_provider.dart';
import 'package:hilody/src/library/state/scan/music_folder_editor_provider.dart';
import 'package:hilody/src/library/state/scan_providers.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/platform/domain/local_audio_catalog.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:material_ui/material_ui.dart';

import 'library_host.dart';

const _music = '/storage/emulated/0/Music';

/// The real exclusion store with two switches: [gate] holds an exclusion
/// until the test lets it through, [failInclude] makes an undo fail.
class _Exclusions implements FolderExclusions {
  _Exclusions(this._inner);

  final FolderExclusions _inner;
  Completer<void>? gate;
  bool failInclude = false;

  @override
  Future<void> exclude(
    MusicFolder folder,
    String folderKey, {
    required String displayPath,
  }) async {
    await gate?.future;
    await _inner.exclude(folder, folderKey, displayPath: displayPath);
  }

  @override
  Future<void> include(MusicFolder folder, String folderKey) async {
    if (failInclude) throw StateError('disk full');
    await _inner.include(folder, folderKey);
  }

  @override
  Stream<List<({String folderKey, String displayPath})>> watch(
    MusicFolder folder,
  ) => _inner.watch(folder);
}

Future<(LibraryHarness, _Exclusions)> _open(
  WidgetTester tester, {
  List<Override> extra = const [],
}) async {
  late _Exclusions exclusions;
  final h = await openLibrary(
    tester,
    android: true,
    overrides: [
      folderExclusionsProvider.overrideWith(
        (ref) => exclusions = _Exclusions(
          FolderExclusionRepository(
            ref.watch(appDatabaseProvider),
            ref.watch(libraryScanCommandsProvider),
          ),
        ),
      ),
      ...extra,
    ],
  );
  h.catalog.folders = const [
    AudioFolderSummary(path: _music, audioCount: 10),
    AudioFolderSummary(path: '$_music/Hi-Res', audioCount: 4),
  ];
  h.settings.container.invalidate(audioFoldersProvider);
  await tester.pumpAndSettle();
  // Reading it once makes sure the page holds the store the tests drive.
  h.settings.container.read(folderExclusionsProvider);
  return (h, exclusions);
}

Future<void> _addMusic(WidgetTester tester, LibraryHarness h) async {
  await h.settings.container.read(musicFolderEditorProvider).addFolder(_music);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a pick written after the sheet was dismissed still rescans and '
      'says so', (tester) async {
    final (h, exclusions) = await _open(tester);
    await _addMusic(tester, h);
    final before = h.scanner.rescans;
    exclusions.gate = Completer<void>();

    await tester.tap(find.text('Add excluded folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hi-Res'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exclude “Hi-Res”'));
    await tester.pump();
    // The user taps outside the sheet while the write is still running.
    await tester.tapAt(const Offset(200, 20));
    await tester.pumpAndSettle();
    expect(find.text('Exclude “Hi-Res”'), findsNothing);
    expect(h.scanner.rescans, before);

    exclusions.gate!.complete();
    await tester.pumpAndSettle();
    expect(h.scanner.rescans, before + 1);
    expect(find.text('Excluded “Hi-Res” · rescanning'), findsOneWidget);
  });

  testWidgets('Undo that cannot be saved says so and rescans nothing', (
    tester,
  ) async {
    final (h, exclusions) = await _open(tester);
    await _addMusic(tester, h);
    await tester.tap(find.text('Add excluded folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hi-Res'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Exclude “Hi-Res”'));
    await tester.pumpAndSettle();
    final afterExclude = h.scanner.rescans;

    exclusions.failInclude = true;
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    expect(find.text('Could not save that change. Try again.'), findsOneWidget);
    expect(h.scanner.rescans, afterExclude);
    expect(find.text('Internal storage › Music › Hi-Res'), findsOneWidget);
  });

  testWidgets('Try again recovers when the chosen folders failed to load', (
    tester,
  ) async {
    var reads = 0;
    final (h, _) = await _open(
      tester,
      extra: [
        musicFoldersProvider.overrideWith((ref) {
          reads++;
          // The first read fails, the next one (after an invalidate) works.
          return reads == 1
              ? Stream<List<MusicFolder>>.error(StateError('db busy'))
              : Stream.value(const <MusicFolder>[]);
        }),
      ],
    );
    expect(h.settings.container.read(musicFoldersProvider).hasError, isTrue);
    await tester.tap(find.text('Add folder'));
    await tester.pumpAndSettle();
    expect(find.text('Could not load the folder list'), findsOneWidget);
    await tester.tap(
      find.descendant(
        of: find.byType(BottomSheet),
        matching: find.text('Try again'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Could not load the folder list'), findsNothing);
    expect(find.text('Music'), findsWidgets);
  });

  testWidgets('a level is read as its name, then the folders above it', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    final (_, _) = await _open(tester);
    await tester.tap(find.text('Add folder'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Music'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hi-Res'));
    await tester.pumpAndSettle();
    expect(
      find.semantics.byPredicate(
        (n) => n.getSemanticsData().label.startsWith('Hi-Res, in '),
      ),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets(
    'completing an in-flight pick while the sheet is mid-dismiss does not pop Settings › Library',
    (tester) async {
      final (h, exclusions) = await _open(tester);
      await _addMusic(tester, h);
      exclusions.gate = Completer<void>();

      await tester.tap(find.text('Add excluded folder'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hi-Res'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Exclude “Hi-Res”'));
      await tester.pump();

      // Dismiss the sheet and pump only partway through its exit animation so
      // the sheet state is still mounted while its route is already inactive.
      await tester.tapAt(const Offset(200, 20));
      await tester.pump(const Duration(milliseconds: 50));

      exclusions.gate!.complete();
      await tester.pumpAndSettle();

      // The underlying Library settings route must stay on screen.
      expect(
        h
            .settings
            .router
            .routerDelegate
            .currentConfiguration
            .last
            .matchedLocation,
        SettingsPaths.library,
      );
      expect(find.text('Excluded “Hi-Res” · rescanning'), findsOneWidget);
    },
  );
}
