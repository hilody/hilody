import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:hilody/src/database/folder_exclusion.dart'
    show excludedFolderKeys;
import 'package:hilody/src/library/data/scan/scan_folders.dart';
import 'package:hilody/src/library/state/folder_exclusion_providers.dart';
import 'package:hilody/src/library/state/music_folders_providers.dart';
import 'package:hilody/src/platform/domain/local_audio_catalog.dart';
import 'package:hilody/src/platform/domain/media_permissions.dart';
import 'package:hilody/src/platform/domain/storage_volumes.dart';
import 'package:hilody/src/library/domain/music_folder.dart';
import 'package:material_ui/material_ui.dart';

import 'support/first_run_host.dart';

import 'package:hilody/src/screens/settings/state/appearance_settings.dart';

const _music = '/storage/emulated/0/Music';
const _sd = StorageVolume(
  root: '/storage/1234-ABCD',
  kind: StorageVolumeKind.sdCard,
);
const _useThis = 'Use this folder';
const _internal = 'Internal storage';

/// An exclusion store whose writes fail, to see the picker stay open.
class _FailingExclusions implements FolderExclusions {
  @override
  Future<void> exclude(
    MusicFolder folder,
    String folderKey, {
    required String displayPath,
  }) async => throw StateError('disk full');

  @override
  Future<void> include(MusicFolder folder, String folderKey) async =>
      throw StateError('disk full');

  @override
  Stream<List<({String folderKey, String displayPath})>> watch(
    MusicFolder folder,
  ) => const Stream.empty();
}

Future<FirstRunHarness> _pump(
  WidgetTester tester,
  List<AudioFolderSummary> folders, {
  List<StorageVolume> volumes = const [androidInternal],
  List<Override> overrides = const [],
}) => pumpFirstRun(
  tester,
  android: true,
  height: 2600,
  permission: perms(
    MediaPermissionStatus.granted,
    MediaPermissionStatus.granted,
  ),
  catalog: FakeCatalog(android: true)..folders = folders,
  child: const SheetHost(),
  volumes: volumes,
  overrides: overrides,
);

Future<void> _open(WidgetTester tester, String button) async {
  await tester.tap(find.text(button));
  await frames(tester);
}

/// Taps [text] (a row, or the header title to go one level up).
Future<void> _tap(WidgetTester tester, String text) async {
  await tester.tap(find.text(text));
  await frames(tester);
}

Future<List<String>> _roots(FirstRunHarness h) async => [
  for (final f in await liveScanFolders(h.db)) f.root,
];

void main() {
  group('add picker levels', () {
    final folders = const [
      AudioFolderSummary(path: _music, audioCount: 10),
      AudioFolderSummary(path: '$_music/Rock', audioCount: 4),
      AudioFolderSummary(
        path: '/storage/emulated/0/Podcasts/Tech',
        audioCount: 2,
      ),
      AudioFolderSummary(path: '/storage/emulated/0/Download', audioCount: 18),
    ];

    testWidgets('a language change rewords the level on screen', (
      tester,
    ) async {
      final h = await _pump(tester, folders);
      await h.container.read(appLanguageProvider.notifier).set(AppLanguage.en);
      await frames(tester);
      await _open(tester, SheetHost.openAdd);
      expect(find.text(_internal), findsOneWidget);
      await h.container.read(appLanguageProvider.notifier).set(AppLanguage.vi);
      await tester.pumpAndSettle();
      expect(find.text(_internal), findsNothing);
      expect(find.text('Bộ nhớ trong'), findsOneWidget);
    });

    testWidgets('the primary button says why a folder cannot be used', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final h = await _pump(tester, folders);
      await h.editor.addFolder(_music, fromCatalog: true);
      await h.editor.addFolder(
        '/storage/emulated/0/Podcasts/Tech',
        fromCatalog: true,
      );
      await tester.pumpAndSettle();
      await _open(tester, SheetHost.openAdd);

      // One volume: the picker opens straight in it; it is not addable.
      expect(find.text(_internal), findsOneWidget);
      expectPrimaryButton(tester, _useThis, enabled: false);
      // A chosen folder stays listed and says so, with its counts.
      expect(
        find.text('Already a music folder · 14 songs · 1 folder'),
        findsOneWidget,
      );

      await _tap(tester, 'Music');
      expectPrimaryButton(tester, 'Already a music folder', enabled: false);
      await _tap(tester, 'Rock');
      expectPrimaryButton(
        tester,
        'Already inside a music folder',
        enabled: false,
      );
      expect(find.text('$_internal › Music'), findsOneWidget);
      await _tap(tester, 'Rock');
      await _tap(tester, 'Music');
      expect(find.text(_internal), findsOneWidget);

      await _tap(tester, 'Podcasts');
      expectPrimaryButton(
        tester,
        'Contains the music folder “Tech”',
        enabled: false,
      );
      await _tap(tester, 'Podcasts');

      await _tap(tester, 'Download');
      expectPrimaryButton(tester, _useThis, enabled: true);
      handle.dispose();
    });

    testWidgets('Use this folder adds the one folder the picker stands in', (
      tester,
    ) async {
      final h = await _pump(tester, folders);
      await _open(tester, SheetHost.openAdd);
      await _tap(tester, 'Download');
      await tester.tap(find.text(_useThis));
      await frames(tester);
      expect(find.byType(BottomSheet), findsNothing);
      expect(await _roots(h), ['/storage/emulated/0/Download']);
      // First run: no snack bar.
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('Back goes one level up and closes at the top', (tester) async {
      await _pump(tester, folders);
      await _open(tester, SheetHost.openAdd);
      await _tap(tester, 'Music');
      await _tap(tester, 'Rock');
      expect(find.text('$_internal › Music'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await frames(tester);
      expect(find.text(_internal), findsOneWidget);
      expect(find.byType(BottomSheet), findsOneWidget);
      await tester.binding.handlePopRoute();
      await frames(tester);
      expect(find.byType(BottomSheet), findsOneWidget);
      // Now at the volume: Back closes.
      await tester.binding.handlePopRoute();
      await frames(tester);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('two volumes: a list of volumes first, then the volume', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final h = await _pump(
        tester,
        const [
          AudioFolderSummary(path: _music, audioCount: 3),
          AudioFolderSummary(path: '/storage/1234-ABCD/Albums', audioCount: 2),
        ],
        volumes: const [androidInternal, _sd],
      );
      await _open(tester, SheetHost.openAdd);

      expect(find.text('Storage'), findsOneWidget);
      expect(find.text(_internal), findsOneWidget);
      expect(find.text('SD card'), findsOneWidget);
      expectPrimaryButton(tester, _useThis, enabled: false);

      await _tap(tester, 'SD card');
      expect(find.text('Storage'), findsOneWidget);
      expect(find.text('Albums'), findsOneWidget);
      expectPrimaryButton(tester, _useThis, enabled: false);

      await _tap(tester, 'Albums');
      expect(find.text('SD card'), findsOneWidget);
      expectPrimaryButton(tester, _useThis, enabled: true);
      await tester.tap(find.text(_useThis));
      await frames(tester);
      expect(await _roots(h), ['/storage/1234-ABCD/Albums']);
      handle.dispose();
    });

    testWidgets('a folder on no known volume is listed by its full path '
        'and can be used', (tester) async {
      final h = await _pump(tester, const [
        AudioFolderSummary(path: '/mnt/disk/Music', audioCount: 2),
      ], volumes: const []);
      await _open(tester, SheetHost.openAdd);
      expect(find.text('Storage'), findsOneWidget);
      expect(find.text('/mnt/disk/Music'), findsOneWidget);

      await _tap(tester, '/mnt/disk/Music');
      expect(find.text('No sub-folders.'), findsOneWidget);
      await tester.tap(find.text(_useThis));
      await frames(tester);
      expect(await _roots(h), ['/mnt/disk/Music']);
    });
  });

  group('exclusion picker levels', () {
    final folders = const [
      AudioFolderSummary(path: _music, audioCount: 10),
      AudioFolderSummary(path: '$_music/Rock', audioCount: 4),
      AudioFolderSummary(path: '$_music/Ringtones', audioCount: 3),
      AudioFolderSummary(
        path: '$_music/Original Motion Picture Soundtrack Collection',
        audioCount: 1,
      ),
    ];

    Future<FirstRunHarness> pumpWithMusic(
      WidgetTester tester, {
      List<Override> overrides = const [],
    }) async {
      final h = await _pump(tester, folders, overrides: overrides);
      await h.editor.addFolder(_music, fromCatalog: true);
      await tester.pumpAndSettle();
      return h;
    }

    testWidgets('Exclude “Rock” writes one exclusion and closes', (
      tester,
    ) async {
      final h = await pumpWithMusic(tester);
      await _open(tester, SheetHost.openExclude);
      await _tap(tester, 'Rock');
      await tester.tap(find.text('Exclude “Rock”'));
      await frames(tester);

      expect(find.byType(BottomSheet), findsNothing);
      final owner = (await h.container.read(musicFoldersProvider.future))
          .single;
      expect(await excludedFolderKeys(h.db, owner.sourceId), ['Rock']);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('an excluded folder is dimmed with its reason and cannot be '
        'opened', (tester) async {
      final h = await pumpWithMusic(tester);
      final owner = (await h.container.read(musicFoldersProvider.future))
          .single;
      await h.editor.excludeFolder(
        owner,
        '$_music/Ringtones',
        fromCatalog: true,
      );
      await tester.pumpAndSettle();
      await _open(tester, SheetHost.openExclude);

      expect(find.text('Excluded'), findsOneWidget);
      await tester.tap(find.text('Ringtones'));
      await frames(tester);
      // Still in Music: its other sub-folders are listed.
      expect(find.text('Rock'), findsOneWidget);
      expect(find.text('Music'), findsOneWidget);
    });

    testWidgets('a long folder name is cut in the primary label only', (
      tester,
    ) async {
      await pumpWithMusic(tester);
      await _open(tester, SheetHost.openExclude);
      await _tap(tester, 'Original Motion Picture Soundtrack Collection');
      expect(find.text('Exclude “Original Motion Pict…”'), findsOneWidget);
      expect(
        find.text('Original Motion Picture Soundtrack Collection'),
        findsOneWidget,
      );
    });

    testWidgets('several music folders: a list first, same names say where '
        'they are', (tester) async {
      final h = await _pump(tester, const [
        AudioFolderSummary(
          path: '/storage/emulated/0/A/Music/Pop',
          audioCount: 1,
        ),
        AudioFolderSummary(path: '/storage/emulated/0/B/Music', audioCount: 2),
        AudioFolderSummary(path: '/storage/emulated/0/Podcasts', audioCount: 3),
      ]);
      for (final root in [
        '/storage/emulated/0/A/Music',
        '/storage/emulated/0/B/Music',
        '/storage/emulated/0/Podcasts',
      ]) {
        await h.editor.addFolder(root, fromCatalog: true);
      }
      await tester.pumpAndSettle();
      await _open(tester, SheetHost.openExclude);

      expect(find.text('All folders'), findsOneWidget);
      expect(find.text('$_internal › A · Music'), findsOneWidget);
      expect(find.text('$_internal › B · Music'), findsOneWidget);
      expect(find.text('Podcasts'), findsOneWidget);

      await _tap(tester, '$_internal › A · Music');
      expect(find.text('Pop'), findsOneWidget);
      // Up from a music folder goes back to the list.
      await _tap(tester, '$_internal › A · Music');
      expect(find.text('Podcasts'), findsOneWidget);
    });

    testWidgets('a failed write keeps the picker open and says so above it', (
      tester,
    ) async {
      final h = await pumpWithMusic(
        tester,
        overrides: [
          folderExclusionsProvider.overrideWithValue(_FailingExclusions()),
        ],
      );
      await _open(tester, SheetHost.openExclude);
      await _tap(tester, 'Rock');
      await tester.tap(find.text('Exclude “Rock”'));
      await frames(tester);

      expect(find.byType(BottomSheet), findsOneWidget);
      expect(find.text('Exclude “Rock”'), findsOneWidget);
      expect(
        find.text('Could not save that change. Try again.'),
        findsOneWidget,
      );
      final owner = (await h.container.read(musicFoldersProvider.future))
          .single;
      expect(await excludedFolderKeys(h.db, owner.sourceId), isEmpty);
    });
  });
}
