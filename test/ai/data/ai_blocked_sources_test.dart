import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/state/track_search_provider.dart';

import '../../database/support/test_db.dart';
import '../../library/search/search_test_support.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late int localSong;
  late int blockedSong;

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    final local = await addSource(db, uid: 'local');
    final blocked = await addSource(db, uid: 'blocked', kind: 'webdav');
    localSong = await addSearchTrack(
      db,
      local,
      locator: 'a.flac',
      title: 'Openword',
    );
    blockedSong = await addSearchTrack(
      db,
      blocked,
      locator: 'b.flac',
      title: 'Secretword',
    );
    container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
  });

  test('the AI lookup and search skip a source kept from the AI', () async {
    final ids = [blockedSong, localSong];
    final found = await container.read(aiTrackLookupProvider).playableOf(ids);
    expect(found.visible.map((t) => t.id.value), [localSong]);
    expect(found.absent, [blockedSong]);
    final search = await container
        .read(aiTrackSearchProvider)
        .searchTracks('secretword');
    expect(search.total, 0);
    expect(search.rows, isEmpty);
    // The library's own lookups still see it.
    final own = await container.read(trackLookupProvider).visibleOf(ids);
    expect(own.visible, hasLength(2));
  });
}
