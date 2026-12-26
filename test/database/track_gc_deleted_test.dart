import 'package:drift/drift.dart' show TableUpdateQuery, Value, Variable;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/remote_library_folders.dart';

import 'support/pro_like_database.dart';
import 'support/test_db.dart';

const _day = 24 * 60 * 60 * 1000;
const _now = 100 * _day;

void main() {
  late AppDatabase db;
  late int local;
  late int plugin;

  setUp(() async {
    db = openTestDb();
    local = await addSource(db, name: 'local');
    plugin = await addSource(db, kind: SourceKind.plugin, name: 'plugin');
  });
  tearDown(() => db.close());

  Future<Set<int>> remaining() async => {
    for (final t in await db.select(db.tracks).get()) t.id,
  };

  Future<int> cloudMissing({required bool folder}) async {
    final cloud = await addSource(db, kind: 'x-gone', name: 'cloud');
    await addMount(db, cloud, root: '/cloud');
    if (folder) await addRemoteLibraryFolder(db, cloud, 'in', 'in', 1);
    return addAgedTrack(db, cloud, 'in/a', TrackStatus.missing);
  }

  test('missing at the grace boundary, kept one ms before', () async {
    final id = await addAgedTrack(
      db,
      local,
      'a',
      TrackStatus.missing,
      at: _now - missingGraceMs,
    );
    final young = await addAgedTrack(
      db,
      local,
      'b',
      TrackStatus.missing,
      at: _now - missingGraceMs + 1,
    );
    expect(await collectOrphanTracks(db, now: _now), 1);
    expect(await remaining(), {young});
    expect(await remaining(), isNot(contains(id)));
  });

  test('a missing cloud song goes after a later scan', () async {
    await cloudMissing(folder: true);
    await db.customStatement('UPDATE source_mounts SET last_scan_at = ?', [
      1000 + missingGraceMs,
    ]);
    expect(await collectOrphanTracks(db, now: _now), 1);
  });

  test(
    'a missing song of a cloud source without folders goes as before',
    () async {
      await cloudMissing(folder: false);
      expect(await collectOrphanTracks(db, now: _now), 1);
    },
  );

  test('a missing song of a removed cloud account goes as before', () async {
    await cloudMissing(folder: true);
    // Not removeSource: it would already turn the song hidden.
    await db.customStatement(
      "UPDATE sources SET deleted_at = 5 WHERE kind = 'x-gone'",
    );
    expect(await collectOrphanTracks(db, now: _now), 1);
  });

  test('hidden at the grace boundary, kept one ms before', () async {
    await addAgedTrack(
      db,
      local,
      'a',
      TrackStatus.hidden,
      at: _now - hiddenGraceMs,
    );
    final young = await addAgedTrack(
      db,
      local,
      'b',
      TrackStatus.hidden,
      at: _now - hiddenGraceMs + 1,
    );
    expect(await collectOrphanTracks(db, now: _now), 1);
    expect(await remaining(), {young});
  });

  test('hidden past grace in a removed source', () async {
    final id = await addAgedTrack(db, local, 'a', TrackStatus.present);
    await addMount(db, local, root: '/m');
    await removeSource(db, local, 1000);
    expect(await collectOrphanTracks(db, now: _now), 1);
    expect(await remaining(), isNot(contains(id)));
  });

  test('hidden past grace in a live source with an enabled mount', () async {
    await addMount(db, local, root: '/m');
    final id = await addAgedTrack(db, local, 'a', TrackStatus.hidden);
    expect(await collectOrphanTracks(db, now: _now), 1);
    expect(await remaining(), isNot(contains(id)));
  });

  test('remote at the grace boundary, kept one ms before', () async {
    await addAgedTrack(
      db,
      plugin,
      'a',
      TrackStatus.remote,
      at: _now - remoteGraceMs,
    );
    final young = await addAgedTrack(
      db,
      plugin,
      'b',
      TrackStatus.remote,
      at: _now - remoteGraceMs + 1,
    );
    expect(await collectOrphanTracks(db, now: _now), 1);
    expect(await remaining(), {young});
  });

  test(
    'a watcher of every owned child table is told when the GC deletes',
    () async {
      await addAgedTrack(db, local, 'a', TrackStatus.missing);
      final told = <String>{};
      final subs = [
        for (final t in [...trackOwnedChildTables, 'tracks', 'track_search'])
          db
              .tableUpdates(TableUpdateQuery.onTableName(t))
              .listen((_) => told.add(t)),
      ];
      addTearDown(() async {
        for (final s in subs) {
          await s.cancel();
        }
      });
      expect(await collectOrphanTracks(db, now: _now), 1);
      await pumpEventQueue();
      expect(told, {...trackOwnedChildTables, 'tracks', 'track_search'});
    },
  );

  test('children and the search row go with the track', () async {
    final id = await addAgedTrack(db, local, 'a', TrackStatus.missing);
    await db.customStatement(
      'INSERT INTO track_details (track_id) VALUES (?)',
      [id],
    );
    await db
        .into(db.playStats)
        .insert(PlayStatsCompanion.insert(trackId: Value(id), playCount: 0));
    await db.customStatement(
      "INSERT INTO track_lyrics_choices (track_id, mode, updated_at) VALUES (?, 'off', 1)",
      [id],
    );
    await db.customStatement(
      'INSERT INTO lyrics_pins (track_id, uid, provider_id, provider_name, '
      "remote_id, plain_text, pinned_at, updated_at) VALUES (?, 'pin:a', 'p', 'P', 'r', 'w', 1, 1)",
      [id],
    );
    await db.customStatement(
      'INSERT INTO lyrics_rejects (track_id, provider_id, remote_id, rejected_at) '
      "VALUES (?, 'p', 'r', 1)",
      [id],
    );
    await db.customStatement(
      "INSERT INTO track_translation_prefs (track_id, target_lang, updated_at) VALUES (?, 'vi', 1)",
      [id],
    );
    await db.customStatement(
      "INSERT INTO track_reading_prefs (track_id, enabled, style, source, updated_at) "
      "VALUES (?, 1, 'romajiOnly', 'auto', 1)",
      [id],
    );
    await db.customStatement(
      "INSERT INTO track_composers (track_id, composer_key, composer_name, position) VALUES (?, 'c', 'C', 0)",
      [id],
    );
    await db.customStatement(
      "INSERT INTO track_album_artists (track_id, artist_key, artist_name, position) VALUES (?, 'o', 'O', 0)",
      [id],
    );
    await db.customStatement(
      "INSERT INTO track_genres (track_id, genre_key, genre_name, position) VALUES (?, 'g', 'G', 0)",
      [id],
    );
    expect(await collectOrphanTracks(db, now: _now), 1);
    for (final t in [
      'track_composers',
      'track_album_artists',
      'track_genres',
      'track_details',
      'play_stats',
      'track_lyrics_choices',
      'lyrics_pins',
      'lyrics_rejects',
      'track_translation_prefs',
      'track_reading_prefs',
      'tracks',
    ]) {
      expect(
        await db.customSelect('SELECT 1 FROM $t').get(),
        isEmpty,
        reason: t,
      );
    }
    final fts = await db
        .customSelect(
          'SELECT 1 FROM track_search WHERE rowid = ?',
          variables: [Variable.withInt(id)],
        )
        .get();
    expect(fts, isEmpty);
  });

  test('a collected track (absent afterwards) takes its lyrics choice row along, a live one keeps its', () async {
    final gone = await addAgedTrack(db, local, 'a', TrackStatus.missing);
    final live = await addAgedTrack(db, local, 'b', TrackStatus.present);
    for (final id in [gone, live]) {
      await db.customStatement(
        "INSERT INTO track_lyrics_choices (track_id, mode, updated_at) VALUES (?, 'off', 1)",
        [id],
      );
    }
    expect(await collectOrphanTracks(db, now: _now), 1);
    final rows = await db
        .customSelect('SELECT track_id FROM track_lyrics_choices')
        .get();
    expect([for (final r in rows) r.read<int>('track_id')], [live]);
  });

  test('a stream on tracks re-emits and the count is exact', () async {
    for (var i = 0; i < 3; i++) {
      await addAgedTrack(db, local, 'm$i', TrackStatus.missing);
    }
    await addAgedTrack(db, local, 'keep', TrackStatus.present);
    final seen = <int>[];
    final sub = db.select(db.tracks).watch().listen((r) => seen.add(r.length));
    await pumpEventQueue();
    expect(await collectOrphanTracks(db, now: _now), 3);
    await pumpEventQueue();
    await sub.cancel();
    expect(seen, [4, 1]);
  });

  test('runs inside a transaction of another database object', () async {
    final pro = ProLikeDatabase.connect(db.sharedConnection);
    addTearDown(pro.close);
    await db.customSelect('SELECT 1').get();
    await pro.createOwnTables();
    await addAgedTrack(db, local, 'a', TrackStatus.missing);
    final deleted = await pro.transaction(
      () => collectOrphanTracks(pro, now: _now),
    );
    expect(deleted, 1);
    expect(await remaining(), isEmpty);
  });
}
