import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/ui/menus/menu_loaders.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';

import '../../../database/support/test_db.dart';
import '../../../support/memory_settings_store.dart';
import '../../browse/support/library_fixture.dart';
import 'menu_fixtures.dart';

/// Songs of a source this build does not have, as after the app is installed
/// over a build that had it: their stored paths are that source's ids.
void main() {
  test('no menu links into a folder of a source it does not have', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        extensionRegistryProvider.overrideWithValue(ExtensionRegistry()),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        favoriteTrackIdsProvider.overrideWith(
          (ref) => Stream.value(<TrackId>{}),
        ),
      ],
    );
    addTearDown(container.dispose);
    final source = await addSource(db, kind: 'chats', uid: 'c');
    final id = await addLibraryTrack(
      db,
      source: source,
      locator: '100/7/a.mp3',
      artists: ['Ann'],
      album: 'Al',
      albumArtist: 'Ann',
    );

    Iterable<MenuItemSpec> rows(MenuSpec spec) => [
      for (final g in spec.groups) ...g,
      for (final page in spec.pages.values)
        for (final g in page.groups) ...g,
    ];
    final specs = [
      await songMenuSpec(
        container,
        env(),
        TrackInfo(
          id: TrackId(id),
          title: 'Song',
          status: TrackAvailability.present,
          relPath: '100/7/a.mp3',
        ),
        const MenuOrigin.list(),
      ),
      await albumMenuSpec(
        container,
        env(),
        AlbumKey('ann', 'al'),
        const MenuOrigin.list(),
      ),
      await artistMenuSpec(
        container,
        env(),
        ArtistKey('ann'),
        const MenuOrigin.list(),
      ),
    ];

    for (final spec in specs) {
      expect(rows(spec).where((r) => r.id == MenuItemId.goFolder), isEmpty);
      for (final row in rows(spec)) {
        expect('${row.title} ${row.subtitle}', isNot(contains('100')));
      }
    }
  });
}
