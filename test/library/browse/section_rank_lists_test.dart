import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/data/browse/album_artist_queries.dart';
import 'package:kanaru/src/library/state/browse/collection_providers.dart';

import '../../database/support/test_db.dart';
import 'support/library_fixture.dart';

void main() {
  late AppDatabase db;
  late int src;

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    src = await addSource(db);
  });

  test('albums of the same year: # names first, then a-z', () async {
    for (final (i, album) in ['Abbey', '夜', '1989', 'Zed'].indexed) {
      await addLibraryTrack(
        db,
        source: src,
        locator: '$i.flac',
        album: album,
        year: 2020,
      );
    }
    final newest = await albumSummaries(db, newestFirst: true);
    expect([for (final a in newest) a.title], ['1989', '夜', 'Abbey', 'Zed']);
    final byName = await albumSummaries(db);
    expect([for (final a in byName) a.title], ['1989', '夜', 'Abbey', 'Zed']);
  });

  test('language tab: native names outside a-z first, unknown last', () async {
    for (final (i, lang) in ['en', 'ja', 'de', 'ko'].indexed) {
      await addLibraryTrack(
        db,
        source: src,
        locator: '$i.flac',
        language: lang,
      );
    }
    await addLibraryTrack(db, source: src, locator: 'u.flac');
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    final sub = container.listen(languageSummariesProvider, (_, _) {});
    addTearDown(sub.close);
    final list = await container.read(languageSummariesProvider.future);
    expect([for (final l in list) l.code], ['jpn', 'kor', 'deu', 'eng', null]);
  });
}
