import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/extension/domain/local_copies.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/state/cloud/cloud_account_states_impl.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/ui/menus/menu_loaders.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/platform/state/network_cost_provider.dart';
import 'package:hilody/src/playback/state/playback_data_providers.dart';

import '../../../database/support/test_db.dart';
import '../../../online/proxy/support/scripted_network_cost.dart';
import '../../../playback/support/fake_local_copies.dart';
import '../../browse/support/library_fixture.dart';
import 'menu_fixtures.dart';

/// The head of a cloud song's menu when the song has a local copy. Both song
/// statuses: `present` opens the library menu, `remote` the online one.
void main() {
  for (final status in [TrackStatus.present, TrackStatus.remote]) {
    for (final (gone, blocked) in [
      (true, l10n.cloudGone('Nhà')),
      (false, l10n.cloudNetwork),
    ]) {
      test('a $status song, ${gone ? 'gone' : 'offline'}: the copy lifts the '
          'block in the menu head', () async {
        final db = openTestDb();
        addTearDown(db.close);
        final copies = FakeLocalCopies();
        final container = ProviderContainer(
          overrides: [
            extensionRegistryProvider.overrideWithValue(
              ExtensionRegistry()..install(const [OnlineExtension()]),
            ),
            appDatabaseProvider.overrideWithValue(db),
            favoriteTrackIdsProvider.overrideWith(
              (ref) => Stream.value(<TrackId>{}),
            ),
            localCopiesProvider.overrideWithValue(copies),
            cloudAccountStatesOverride((_) => null),
            networkCostProvider.overrideWithValue(
              ScriptedCost()..current = NetworkCostLevel.offline,
            ),
            cloudStatusProvider.overrideWith(
              (_, _) => Stream.value(
                const CloudSyncStatus(
                  SyncPhase.failed,
                  error: SourceError(SourceErrorKind.offline),
                ),
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        final source = await addSource(
          db,
          kind: SourceKind.subsonic,
          uid: 'uid-nha',
          name: 'Nhà',
        );
        final id = await addLibraryTrack(
          db,
          source: source,
          locator: 'x',
          status: status,
        );
        final info = TrackInfo(
          id: TrackId(id),
          title: 'Song',
          status: status == TrackStatus.remote
              ? TrackAvailability.remote
              : TrackAvailability.present,
          relPath: 'x',
          cloudSourceUid: 'uid-nha',
          cloudSourceKind: SourceKind.subsonic,
          cloudGone: gone,
        );
        Future<String?> note() async => (await songMenuSpec(
          container,
          env(),
          info,
          const MenuOrigin.list(),
        )).header.note;

        expect(await note(), contains(blocked));
        copies.ready = {
          id: LocalCopyFile(fileName: '$id.flac', format: 'flac'),
        };
        expect(await note(), 'Nhà');
      });
    }
  }

  test(
    'a lapsed source: the copy lifts the Pro line in the menu head',
    () async {
      final db = openTestDb();
      addTearDown(db.close);
      final copies = FakeLocalCopies();
      var lapsed = false;
      final container = ProviderContainer(
        overrides: [
          extensionRegistryProvider.overrideWithValue(
            ExtensionRegistry()..install(const [OnlineExtension()]),
          ),
          appDatabaseProvider.overrideWithValue(db),
          favoriteTrackIdsProvider.overrideWith(
            (ref) => Stream.value(<TrackId>{}),
          ),
          localCopiesProvider.overrideWithValue(copies),
          cloudAccountStatesOverride((_) => null),
          cloudSourceBlockProvider.overrideWith(
            (_, _) => CloudSourceBlock.locked,
          ),
          cloudSourceLapsedProvider.overrideWith((_, _) => lapsed),
        ],
      );
      addTearDown(container.dispose);
      final source = await addSource(
        db,
        kind: SourceKind.subsonic,
        uid: 'uid-nha',
        name: 'Nhà',
      );
      final id = await addLibraryTrack(db, source: source, locator: 'x');
      copies.ready = {id: LocalCopyFile(fileName: '$id.flac', format: 'flac')};
      Future<String?> note() async => (await songMenuSpec(
        container,
        env(),
        TrackInfo(
          id: TrackId(id),
          title: 'Song',
          status: TrackAvailability.present,
          relPath: 'x',
          cloudSourceUid: 'uid-nha',
          cloudSourceKind: SourceKind.subsonic,
        ),
        const MenuOrigin.list(),
      )).header.note;

      expect(await note(), contains(l10n.onlineSourcesLockedHint));
      lapsed = true;
      container.invalidate(cloudSourceLapsedProvider);
      expect(await note(), 'Nhà');
    },
  );
}
