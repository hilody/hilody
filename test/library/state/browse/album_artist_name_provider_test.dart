import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/state/browse/detail_providers.dart';
import 'package:hilody/src/library/state/browse/song_list_providers.dart';
import 'package:hilody/src/media/domain/library_keys.dart';

import '../../../database/support/test_db.dart';
import '../../../support/async_settle.dart';
import '../../browse/support/library_fixture.dart';

void main() {
  test('the album artist name follows a change of the tracks', () async {
    final db = openTestDb();
    addTearDown(db.close);
    final source = await addSource(db);
    final id = await addLibraryTrack(
      db,
      source: source,
      locator: '1.flac',
      album: 'X',
      albumArtist: 'Art',
      owners: ['Art'],
    );
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        browseRefreshIntervalProvider.overrideWithValue(Duration.zero),
      ],
    );
    addTearDown(c.dispose);
    final sub = c.listen(
      albumArtistNameProvider(ArtistKey(groupKey('Art'))),
      (_, _) {},
    );
    await until(() => sub.read().value == 'Art', what: 'the name');
    await db.customUpdate(
      'UPDATE tracks SET excluded_at = 1 WHERE id = $id',
      updates: {db.tracks},
    );
    await until(
      () => sub.read().hasValue && sub.read().value == null,
      what: 'the hidden track dropping the name',
    );
  });
}
