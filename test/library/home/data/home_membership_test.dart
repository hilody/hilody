import 'package:drift/drift.dart' show Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/library/data/home/home_sql.dart';

import '../../../database/support/test_db.dart';
import 'home_fixture.dart';

/// How an online song the user put in the Library reads on Home.
void main() {
  late AppDatabase db;
  late Map<String, int> ids;

  setUp(() async {
    db = openTestDb();
    final src = await addSource(db);
    final plugin = await addPluginSource(db, 'install-a');
    ids = {
      'present': await addLibraryTrack(db, src, 'present'),
      'remote': await addRemoteTrack(db, plugin, 'remote-a'),
      'outside': await addRemoteTrack(db, plugin, 'remote-b'),
    };
    await db.customStatement('UPDATE tracks SET in_library = 1 WHERE id = ?', [
      ids['remote'],
    ]);
  });
  tearDown(() => db.close());

  Future<Set<String>> passing(String predicate) async {
    final rows = await db
        .customSelect('SELECT t.id FROM tracks t WHERE $predicate')
        .get();
    final byId = {for (final e in ids.entries) e.value: e.key};
    return {for (final r in rows) byId[r.read<int>('id')]!};
  }

  test('an online song in the Library is a library song', () async {
    expect(await passing(libraryWhere('t')), {'present', 'remote'});
    expect(await passing(playedWhere('t')), {'present', 'remote', 'outside'});
  });

  test('album and artist keys count local songs only', () async {
    for (final name in ['present', 'remote']) {
      final id = ids[name]!;
      await db.customStatement(
        'UPDATE tracks SET album_artist_key = ?1, album_title_key = ?1 '
        'WHERE id = ?2',
        ['album-$name', id],
      );
      await db.customStatement(
        'INSERT INTO track_artists (track_id, artist_key, artist_name, position) '
        'VALUES (?, ?, ?, 0)',
        [id, 'artist-$name', name],
      );
      await addPlay(db, id, playedAt: 5000);
    }
    Future<Set<String>> keys(String sql, String column) async => {
      for (final r
          in await db
              .customSelect(
                sql,
                variables: [Variable.withInt(10), Variable.withInt(10)],
              )
              .get())
        r.read<String>(column),
    };
    expect(await keys(homeAlbumKeysSql, 'artist_key'), {'album-present'});
    expect(await keys(homeArtistKeysSql, 'key'), {'artist-present'});
  });

  test('a recent play of an online song keeps its artist off the shelf, '
      'also when local songs of that artist were played earlier', () async {
    final local = ids['present']!;
    final online = ids['remote']!;
    for (final id in [local, online]) {
      await db.customStatement(
        'INSERT INTO track_artists (track_id, artist_key, artist_name, position) '
        "VALUES (?, 'shared', 'Shared', 0)",
        [id],
      );
    }
    await db.customStatement(
      'INSERT INTO track_artists (track_id, artist_key, artist_name, position) '
      "VALUES (?, 'only-online', 'Only', 0)",
      [online],
    );
    await addPlay(db, local, playedAt: 1000);
    await addPlay(db, online, playedAt: 9000);
    final rows = await db
        .customSelect(
          homeArtistKeysSql,
          variables: [Variable.withInt(10), Variable.withInt(10)],
        )
        .get();
    expect(
      {for (final r in rows) r.read<String>('key'): r.read<int>('last')},
      {'shared': 1000},
    );
  });
}
