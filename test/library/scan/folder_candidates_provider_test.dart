import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/domain/scan/folder_list_state.dart';
import 'package:kanaru/src/library/domain/scan/folder_picker_tree.dart';
import 'package:kanaru/src/library/state/music_folders_providers.dart';
import 'package:kanaru/src/library/state/scan/folder_candidates_provider.dart';
import 'package:kanaru/src/library/state/scan/music_folder_editor_provider.dart';
import 'package:kanaru/src/library/state/scan_providers.dart';
import 'package:kanaru/src/platform/domain/local_audio_catalog.dart';
import 'package:kanaru/src/platform/domain/media_permissions.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';

import '../../database/support/test_db.dart';
import '../../screens/first_run/support/first_run_host.dart';
import '../../support/fake_scan_commands.dart';
import '../../support/memory_settings_store.dart';

void main() {
  late FakeCatalog catalog;
  late ProviderContainer container;

  setUp(() {
    final db = openTestDb();
    addTearDown(db.close);
    catalog = FakeCatalog(android: true);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        libraryScanCommandsProvider.overrideWithValue(FakeScanCommands()),
        ...platformOverrides(
          catalog: catalog,
          permissions: FakePermissions(
            perms(MediaPermissionStatus.granted, MediaPermissionStatus.granted),
          ),
          android: true,
        ),
      ],
    );
    addTearDown(container.dispose);
  });

  test('a failed read has no estimate, counts or candidates', () async {
    catalog.result = const AudioFoldersFailed(AudioFoldersFailure.failed);
    expect(await container.read(estimatedTrackCountProvider.future), isNull);
    expect(await container.read(folderCountsProvider.future), isNull);
    expect(
      await container.read(folderCandidatesProvider.future),
      isA<FolderListLoadFailed>(),
    );
  });

  test('an empty index has no estimate or counts, and says so', () async {
    catalog.result = const AudioFoldersListed([]);
    expect(await container.read(estimatedTrackCountProvider.future), isNull);
    expect(await container.read(folderCountsProvider.future), isNull);
    expect(
      await container.read(folderCandidatesProvider.future),
      isA<FolderListNoIndexedMusic>(),
    );
  });

  test('an index with music has an estimate and candidates', () async {
    catalog.folders = [
      const AudioFolderSummary(
        path: '/storage/emulated/0/Music',
        audioCount: 3,
      ),
    ];
    expect(await container.read(estimatedTrackCountProvider.future), 0);
    expect(await container.read(folderCountsProvider.future), isNotNull);
    final state = await container.read(folderCandidatesProvider.future);
    expect(state, isA<FolderListReady>());
    expect((state as FolderListReady).candidates, isNotEmpty);
  });

  group('folder picker tree', () {
    const music = '/storage/emulated/0/Music';

    // The provider is autoDispose: a listener keeps it alive while the
    // test awaits its slower inputs (the music folders stream).
    Future<FolderPickerResult> pickerOf(FolderPickerMode mode) {
      final subscription = container.listen(
        folderPickerTreeProvider(mode),
        (_, _) {},
      );
      addTearDown(subscription.close);
      return container.read(folderPickerTreeProvider(mode).future);
    }

    test('a failed read is a failed picker, in both modes', () async {
      catalog.result = const AudioFoldersFailed(AudioFoldersFailure.failed);
      for (final mode in FolderPickerMode.values) {
        expect(await pickerOf(mode), isA<FolderPickerFailed>());
      }
    });

    test('an empty index has no music to add, but the exclude picker keeps '
        'the music folders', () async {
      catalog.result = const AudioFoldersListed([]);
      expect(await pickerOf(FolderPickerMode.add), isA<FolderPickerNoMusic>());
      await container
          .read(musicFolderEditorProvider)
          .addFolder(music, fromCatalog: true);
      await container.read(musicFoldersProvider.future);
      final exclude = await pickerOf(FolderPickerMode.exclude);
      expect(exclude, isA<FolderPickerLoaded>());
      expect((exclude as FolderPickerLoaded).tree.topIds, [music]);
    });

    test('the add tree follows the music folders and the exclude tree the '
        'exclusions', () async {
      catalog.folders = [
        const AudioFolderSummary(path: music, audioCount: 3),
        const AudioFolderSummary(path: '$music/Rock', audioCount: 2),
      ];
      final editor = container.read(musicFolderEditorProvider);
      var add = await pickerOf(FolderPickerMode.add) as FolderPickerLoaded;
      expect(add.tree.verdict(music).kind, AddVerdictKind.ok);

      await editor.addFolder(music, fromCatalog: true);
      await container.read(musicFoldersProvider.future);
      add = await pickerOf(FolderPickerMode.add) as FolderPickerLoaded;
      expect(add.tree.verdict(music).kind, AddVerdictKind.alreadyRoot);
      expect(add.tree.verdict('$music/Rock').kind, AddVerdictKind.insideRoot);

      final owner = (await container.read(musicFoldersProvider.future)).single;
      await editor.excludeFolder(owner, '$music/Rock', fromCatalog: true);
      final exclude =
          await pickerOf(FolderPickerMode.exclude) as FolderPickerLoaded;
      expect(exclude.tree.node('$music/Rock')!.excluded, isTrue);
    });
  });
}
