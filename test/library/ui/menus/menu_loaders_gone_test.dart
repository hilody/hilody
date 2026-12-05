import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/state/favorites_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/media/domain/track_info.dart';
import 'package:kanaru/src/library/ui/menus/menu_loaders.dart';
import 'package:kanaru/src/library/ui/menus/menu_origin.dart';
import 'package:kanaru/src/media/domain/library_keys.dart';

import '../../../database/support/test_db.dart';
import '../../browse/support/library_fixture.dart';
import 'menu_fixtures.dart';

void main() {
  late ProviderContainer container;
  late AppDatabase db;

  setUp(() {
    db = openTestDb();
    addTearDown(db.close);
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        favoriteTrackIdsProvider.overrideWith(
          (ref) => Stream.value(<TrackId>{}),
        ),
      ],
    );
    addTearDown(container.dispose);
  });

  test(
    'the menu of an album that left the library is "gone", not a fault',
    () async {
      await expectLater(
        albumMenuSpec(
          container,
          env(),
          AlbumKey('artist', 'title'),
          const MenuOrigin.list(),
        ),
        throwsA(isA<ItemGoneException>()),
      );
    },
  );

  test('the menu of an artist that left the library is "gone"', () async {
    await expectLater(
      artistMenuSpec(
        container,
        env(),
        ArtistKey('nobody'),
        const MenuOrigin.list(),
      ),
      throwsA(isA<ItemGoneException>()),
    );
  });

  TrackInfo infoOf(int id, TrackAvailability status) => TrackInfo(
    id: TrackId(id),
    title: 'Song',
    status: status,
    relPath: 'x',
  );

  test('the menu of a remote song opens', () async {
    final src = await addSource(db, name: 'Plugin');
    final id = await addLibraryTrack(
      db,
      source: src,
      locator: 'yt-1',
      status: TrackStatus.remote,
    );
    final spec = await songMenuSpec(
      container,
      env(),
      infoOf(id, TrackAvailability.remote),
      const MenuOrigin.list(),
    );
    expect(spec.queueIds, [TrackId(id)]);
  });

  test('the menu of a song that is gone is "gone"', () async {
    final src = await addSource(db, name: 'Music');
    final id = await addLibraryTrack(
      db,
      source: src,
      locator: 'a.flac',
      status: TrackStatus.missing,
    );
    await expectLater(
      songMenuSpec(
        container,
        env(),
        infoOf(id, TrackAvailability.missing),
        const MenuOrigin.list(),
      ),
      throwsA(isA<ItemGoneException>()),
    );
  });
}
