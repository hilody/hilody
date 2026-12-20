import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/state/browse/detail_providers.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/library/ui/menus/menu_loaders.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';

import '../../../database/support/test_db.dart';
import '../../../support/async_settle.dart';
import '../../../support/memory_settings_store.dart';
import '../../browse/support/library_fixture.dart';
import 'menu_fixtures.dart';

/// An album with the album artist "Ann; Bob" has two owners. The joined text
/// is only the album key: links, names and menus go to the real owners.
void main() {
  late ProviderContainer container;
  final album = AlbumKey('ann; bob', 'duet');

  setUp(() async {
    final db = openTestDb();
    addTearDown(db.close);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      ],
    );
    addTearDown(container.dispose);
    final source = await addSource(db);
    await addLibraryTrack(
      db,
      source: source,
      locator: '1.flac',
      artists: ['Cat'],
      album: 'Duet',
      albumArtist: 'Ann; Bob',
    );
  });

  test(
    'the album page lists all owners in tag order, not the joined key',
    () async {
      final sub = container.listen(albumOwnersProvider(album), (_, _) {});
      addTearDown(sub.close);
      final owners = await container.read(albumOwnersProvider(album).future);
      expect(owners.map((o) => (o.key.key, o.name)), [
        ('ann', 'Ann'),
        ('bob', 'Bob'),
      ]);
    },
  );

  test(
    'the album menu "Go to" sub-page lists every owner as its own row',
    () async {
      final spec = await albumMenuSpec(
        container,
        env(),
        album,
        const MenuOrigin.list(),
      );
      final goRow = rowOf(spec, MenuItemId.goTo);
      expect(goRow.page, goToPageKey);
      final page = spec.pages[goToPageKey]!;
      final artists = [
        for (final g in page.groups)
          for (final r in g)
            if (r.id == MenuItemId.goArtist) r,
      ];
      expect(artists.map((r) => r.title), ['Ann', 'Bob']);
      expect(artists.map((r) => (r.action as GoAction).location), [
        LibraryLocations.artist(ArtistKey('ann')),
        LibraryLocations.artist(ArtistKey('bob')),
      ]);
    },
  );

  test(
    'an owner with no track of its own is named by its tag spelling',
    () async {
      final sub = container.listen(
        artistNameProvider(ArtistKey('bob')),
        (_, _) {},
      );
      addTearDown(sub.close);
      expect(sub.read().isLoading, isTrue);
      await until(() => !sub.read().isLoading, what: 'the artist name loads');
      final name = sub.read().value;
      expect(name, 'Bob');
      final spec = await artistMenuSpec(
        container,
        env(),
        ArtistKey('bob'),
        const MenuOrigin.list(),
      );
      expect(spec.header.title, 'Bob');
    },
  );
}
