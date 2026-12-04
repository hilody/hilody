import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/state/browse/detail_providers.dart';
import 'package:kanaru/src/library/ui/library_locations.dart';
import 'package:kanaru/src/library/ui/menus/menu_loaders.dart';
import 'package:kanaru/src/library/ui/menus/menu_model.dart';
import 'package:kanaru/src/library/ui/menus/menu_origin.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';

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

  test('the album page links to the first owner, not the joined key', () async {
    final sub = container.listen(albumOwnerKeyProvider(album), (_, _) {});
    addTearDown(sub.close);
    final owner = await container.read(albumOwnerKeyProvider(album).future);
    expect(owner, 'ann');
  });

  test('the album menu "Go to artist" opens the first owner', () async {
    final spec = await albumMenuSpec(
      container,
      env(),
      album,
      const MenuOrigin.list(),
    );
    final action = rowOf(spec, MenuItemId.goArtist).action;
    expect(action, isA<GoAction>());
    expect(
      (action! as GoAction).location,
      LibraryLocations.artist(ArtistKey('ann')),
    );
  });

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
