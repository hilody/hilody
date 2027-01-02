import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/title_language.dart';
import 'package:hilody/src/media/domain/remote_sources.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/data/match/play_match_store.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/match/play_result.dart';
import 'package:hilody/src/playback/data/track_info_rows.dart';
import 'package:hilody/src/plugins/data/store/plugin_row_types.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';

import '../../database/support/test_db.dart';
import '../../plugins/data/store_test_support.dart';
import '../tracks/tracks_test_support.dart';

class _Detector implements TitleLanguageDetector {
  @override
  Future<List<String?>> detect(List<String> titles) async => [
    for (final _ in titles) null,
  ];
}

const PlayKey _key = (installId: 'view-only', itemId: '1');

void main() {
  late AppDatabase db;
  late PluginRows rows;
  late PlayMatchStore store;
  late RemoteSources sources;
  var clock = 1000;
  final id = testInstallId();

  setUp(() {
    clock = 1000;
    sources = RemoteSources.unknown;
    db = openTestDb();
    rows = PluginRows(db, clock: () => clock);
    store = PlayMatchStore(
      db,
      OnlineTrackWriter(
        db,
        rows,
        configOf(db, rows),
        storageOf(db),
        detector: _Detector(),
        readRules: () => LibraryReadRules.defaults,
        albumGrouping: () => AlbumGrouping.defaults,
        now: () => clock,
      ),
      rows,
      loadRows: (ids) => loadTrackInfos(db, ids),
      remoteSources: () => sources,
      now: () => clock,
    );
  });
  tearDown(() => db.close());

  test('a chosen version is not replaced by a lookup', () async {
    await installStreaming(rows);
    final chosen = await store.saveCard(_key, id, track('mine'), chosen: true);
    final found = await store.saveCard(_key, id, track('found'));
    expect(found, isNot(chosen));
    expect(await store.reuse(_key), chosen);

    final again = await store.saveCard(_key, id, track('next'), chosen: true);
    expect(await store.reuse(_key), again);
  });

  test(
    'a released pick is replaced by a lookup, a later pick is not',
    () async {
      await installStreaming(rows);
      await store.saveCard(_key, id, track('mine'), chosen: true);
      await store.releasePick(_key, before: clock);
      final found = await store.saveCard(_key, id, track('found'));
      expect((await store.matchedOf(_key))!.track, found);

      final started = clock;
      clock += 1000;
      final later = await store.saveCard(
        _key,
        id,
        track('later'),
        chosen: true,
      );
      await store.releasePick(_key, before: started);
      await store.saveCard(_key, id, track('found'));
      expect((await store.matchedOf(_key))!.track, later);
    },
  );

  test('a lookup replaces what a lookup found', () async {
    await installStreaming(rows);
    await store.saveCard(_key, id, track('first'));
    final second = await store.saveCard(_key, id, track('second'));
    expect(await store.reuse(_key), second);
  });

  test('a removed source is not used; from its repository it is', () async {
    await installStreaming(rows);
    final song = await store.saveCard(_key, id, track('t'), chosen: true);
    await rows.remove(id);
    expect(await store.reuse(_key), isNull);
    expect(await db.select(db.playMatches).get(), hasLength(1));
    clock = 2000;
    await installStreaming(rows);
    expect(await store.reuse(_key), song);
  });

  test('a file install installed again is another source', () async {
    const file = PluginSource.file('a.zip');
    await installStreaming(rows, source: file);
    await store.saveCard(_key, id, track('t'));
    await rows.remove(id);
    clock = 2000;
    await installStreaming(rows, source: file);
    expect(await store.reuse(_key), isNull);
  });

  test('a locked source is not used', () async {
    await installStreaming(rows);
    await store.saveCard(_key, id, track('t'));
    sources = RemoteSources({
      id: const RemoteSourceEntry(
        name: 'A',
        live: true,
        account: null,
        locked: true,
      ),
    });
    expect(await store.reuse(_key), isNull);
  });

  test('a collected row is written again; a kept one is not changed', () async {
    await installStreaming(rows);
    final song = await store.saveCard(
      _key,
      id,
      track(
        't',
        title: 'Old name',
        artist: 'Singer',
        duration: const Duration(seconds: 200),
      ),
    );
    await db.customStatement("UPDATE tracks SET title = 'Renamed'");
    expect(await store.reuse(_key), song);
    var row = await db.select(db.tracks).getSingle();
    expect(row.title, 'Renamed');

    await db.customStatement('DELETE FROM track_artists');
    await db.customStatement('DELETE FROM tracks');
    final again = await store.reuse(_key);
    row = await db.select(db.tracks).getSingle();
    expect(row.id, again!.value);
    expect(
      (row.title, row.artist, row.durationMs),
      ('Old name', 'Singer', 200000),
    );
  });

  test('a Library version is used while it is in the Library', () async {
    final source = await addSource(db);
    final song = await addTrack(db, source, locator: 'a');
    await store.saveTrack(_key, TrackId(song));
    expect(await store.reuse(_key), TrackId(song));
    await db.customStatement('UPDATE tracks SET excluded_at = 1');
    expect(await store.reuse(_key), isNull);
  });

  test('a cancelled write leaves no track and no match', () async {
    await installStreaming(rows);
    await expectLater(
      store.saveCard(_key, id, track('t'), cancelled: () => true),
      throwsA(isA<OnlineWriteCancelled>()),
    );
    expect(await db.select(db.tracks).get(), isEmpty);
    expect(await db.select(db.playMatches).get(), isEmpty);

    // The check inside the match's own transaction.
    final source = await addSource(db);
    final song = await addTrack(db, source, locator: 'a');
    await expectLater(
      store.saveTrack(_key, TrackId(song), cancelled: () => true),
      throwsA(isA<OnlineWriteCancelled>()),
    );
    expect(await db.select(db.playMatches).get(), isEmpty);
  });

  test('a list reads every version that is still there', () async {
    await installStreaming(rows);
    final source = await addSource(db);
    final song = await addTrack(db, source, locator: 'a');
    final card = await store.saveCard(_key, id, track('t'));
    await store.saveTrack((
      installId: _key.installId,
      itemId: '2',
    ), TrackId(song));
    await store.saveTrack((installId: 'other', itemId: '3'), TrackId(song));
    final both = await store.watchMatched(_key.installId).first;
    expect(both, {
      '1': (track: card, targetInstall: id),
      '2': (track: TrackId(song), targetInstall: null),
    });

    // Removed from the Library by the user.
    await db.customUpdate(
      'UPDATE tracks SET excluded_at = 1 WHERE id = $song',
      updates: {db.tracks},
    );
    final left = await store.watchMatched(_key.installId).first;
    expect(left.keys, ['1']);
  });
}
