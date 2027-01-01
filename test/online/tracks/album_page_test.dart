import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/library/data/browse/album_artist_queries.dart';
import 'package:hilody/src/library/data/favorites_repository.dart';
import 'package:hilody/src/online/data/run/install_run_queue.dart';
import 'package:hilody/src/online/data/run/online_browse_client.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/online/data/tracks/card_refs.dart';
import 'package:hilody/src/online/data/tracks/online_track_writer.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_detail.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/actions/save_all_loader.dart';
import 'package:hilody/src/online/state/detail/detail_loader.dart';
import 'package:hilody/src/online/state/detail/detail_state.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../database/support/test_db.dart';
import '../../lyrics/support/fake_plugin_runner.dart';
import '../../plugins/data/store_test_support.dart';
import '../state/detail/detail_support.dart' show albumKey;
import 'tracks_test_support.dart';

void main() {
  late AppDatabase db;
  late OnlineTrackWriter writer;
  final id = testInstallId();

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    final rows = PluginRows(db);
    await installStreaming(rows);
    writer = OnlineTrackWriter(db, rows, configOf(db, rows), storageOf(db));
  });

  const page = RunOk('{"title":"Mix","tracks":[{"id":"a","title":"Song"}]}');
  final scripts = DeclaredScripts(id, {
    'music.album': 'album.js',
    'music.playlist': 'playlist.js',
    'music.artist': 'artist.js',
  });

  Future<OnlineCard> albumTrack() async {
    final runner = FakePluginRunner()..on(id, 'music.album', (_, _) => page);
    final client = OnlineBrowseClient(
      runner,
      InstallRunQueue(),
      () async => {},
    );
    final result = await client.album(
      scripts,
      'mix',
      cancel: RunCancel(),
      aiOptions: null,
    );
    return (result as OnlineOk<DetailRead>).value.detail.tracks.single;
  }

  Future<String?> albumLink() async => decodeCardRefs(
    (await db.select(db.trackDetails).getSingleOrNull())?.extraTags,
  ).album?.id;

  test('page titles only fill gaps during refresh and user writes', () async {
    final inferred = await albumTrack();
    await writer.addToLibrary(id, [track('a')]);
    await writer.upsertCards(id, [inferred]);
    expect((await db.select(db.tracks).getSingle()).album, 'Mix');
    await writer.upsertCards(id, [
      track(
        'a',
        album: const CardRef(name: 'Real', id: 'real'),
      ),
    ]);
    expect((await db.select(db.tracks).getSingle()).album, 'Real');
    await writer.refreshAlbums(id, [inferred]);
    expect((await db.select(db.tracks).getSingle()).album, 'Real');
    expect(await albumLink(), 'real');
    await writer.upsertCards(id, [inferred]);
    expect((await db.select(db.tracks).getSingle()).album, 'Real');
    expect(await albumLink(), 'real');
  });

  test(
    'same album title gains a missing link and keeps it on another page',
    () async {
      await writer.addToLibrary(id, [
        track('a', album: const CardRef(name: 'Mix')),
      ]);
      await writer.refreshAlbums(id, [await albumTrack()]);
      expect(await albumLink(), 'mix');
      await writer.refreshAlbums(id, [
        track(
          'a',
          album: const CardRef(name: 'Mix', id: 'explicit'),
        ),
      ]);
      expect(await albumLink(), 'explicit');
      await writer.refreshAlbums(id, [await albumTrack()]);
      expect(await albumLink(), 'explicit');
    },
  );

  test('refresh skips removed, hidden and playlist-only songs', () async {
    await writer.addToLibrary(id, [track('removed'), track('hidden')]);
    await writer.saveAsNewPlaylist(id, name: 'List', cards: [track('list')]);
    await db.customStatement(
      "UPDATE tracks SET in_library = 0 WHERE locator IN ('removed', 'list')",
    );
    await db.customStatement(
      "UPDATE tracks SET status = 'hidden' WHERE locator = 'hidden'",
    );
    await writer.refreshAlbums(id, [
      for (final key in ['removed', 'hidden', 'list'])
        track(key, album: const CardRef(name: 'Record')),
    ]);
    expect((await db.select(db.tracks).get()).map((r) => r.album), [
      null,
      null,
      null,
    ]);
  });

  test(
    'save all carries the album title onto a headerless next page',
    () async {
      final runner = FakePluginRunner()
        ..on(
          id,
          'music.album',
          (_, _) => const RunOk('{"tracks":[{"id":"b","title":"More"}]}'),
        );
      final loader = SaveAllLoader(
        client: OnlineBrowseClient(runner, InstallRunQueue(), () async => {}),
        scripts: scripts,
        key: albumKey,
        cards: [track('a')],
        next: 'more',
        albumTitle: 'Record',
        isCurrent: () => true,
      );
      addTearDown(loader.dispose);
      await loader.start();
      final card = (loader.state.value as SaveDone).cards.last;
      expect(card.id, 'b');
      expect(card.album, CardRef(name: 'Record', id: albumKey.id));
    },
  );

  for (final script in ['music.playlist', 'music.artist']) {
    test('$script titles never become track albums', () async {
      final runner = FakePluginRunner()..on(id, script, (_, _) => page);
      final client = OnlineBrowseClient(
        runner,
        InstallRunQueue(),
        () async => {},
      );
      final load = script == 'music.playlist' ? client.playlist : client.artist;
      final result = await load(
        scripts,
        'mix',
        cancel: RunCancel(),
        aiOptions: null,
      );
      expect(
        (result as OnlineOk<DetailRead>).value.detail.tracks.single.album,
        isNull,
      );
    });
  }

  test('a blocked refresh cannot hold up a successful page', () async {
    final gate = Completer<void>();
    addTearDown(gate.complete);
    var started = false;
    final runner = FakePluginRunner()..on(id, 'music.album', (_, _) => page);
    final client = OnlineBrowseClient(
      runner,
      InstallRunQueue(),
      () async => {},
      refreshAlbums: (_, _) {
        started = true;
        return gate.future;
      },
    );
    final result = await client
        .album(scripts, 'mix', cancel: RunCancel(), aiOptions: null)
        .timeout(const Duration(seconds: 2));
    expect(started, isTrue);
    expect(result, isA<OnlineOk<DetailRead>>());
  });

  test('refresh errors leave the page successful', () async {
    final runner = FakePluginRunner()..on(id, 'music.album', (_, _) => page);
    var started = false;
    final client = OnlineBrowseClient(
      runner,
      InstallRunQueue(),
      () async => {},
      refreshAlbums: (_, _) async {
        started = true;
        throw StateError('write failed');
      },
    );
    final result = await client.album(
      scripts,
      'mix',
      cancel: RunCancel(),
      aiOptions: null,
    );
    expect(started, isTrue);
    expect(result, isA<OnlineOk<DetailRead>>());
  });

  test(
    'browsing fills only saved songs and skips unchanged or empty albums',
    () async {
      await writer.addToLibrary(id, [
        track('a', artist: 'Singer'),
        track('b', album: const CardRef(name: 'Old')),
      ]);
      await writer.upsertCards(id, [track('queue')]);
      final runner = FakePluginRunner()
        ..on(
          id,
          'music.album',
          (_, _) => const RunOk(
            '{"title":"Record","tracks":[{"id":"a","title":"Song"},{"id":"b","title":"Other","album":"Original","albums":[{"id":"one","title":"Original"}]},{"id":"queue","title":"Queued"},{"id":"new","title":"New"}]}',
          ),
        );
      late Future<void> refreshed;
      final client = OnlineBrowseClient(
        runner,
        InstallRunQueue(),
        () async => {},
        refreshAlbums: (install, cards) =>
            refreshed = writer.refreshAlbums(install, cards),
      );
      Future<void> browse() async {
        await client.album(
          DeclaredScripts(id, {'music.album': 'album.js'}),
          'record',
          cancel: RunCancel(),
          aiOptions: null,
        );
        await refreshed;
      }

      await browse();
      final saved = await db.select(db.tracks).get();
      expect(
        {for (final row in saved) row.locator: row.album},
        {'a': 'Record', 'b': 'Original', 'queue': null},
      );
      expect(saved.singleWhere((r) => r.locator == 'a').albumSearch, 'record');
      expect(
        (await albumSummaries(db, ownedBy: 'singer')).single.title,
        'Record',
      );
      expect(
        (await db.select(db.trackDetails).get()).map(
          (r) => decodeCardRefs(r.extraTags).album?.id,
        ),
        unorderedEquals(['record', 'one']),
      );
      Future<int> changes() async =>
          (await db.customSelect('SELECT total_changes() AS n').getSingle())
              .read<int>('n');
      final before = await changes();
      await browse();
      await writer.refreshAlbums(id, [
        track('a', album: const CardRef(name: '  ')),
        track('b'),
      ]);
      expect(await changes(), before);
    },
  );

  test('search replaces an old album and clears a stale album link', () async {
    await writer.addToLibrary(id, [
      track(
        'a',
        album: const CardRef(name: 'Old', id: 'old'),
      ),
    ]);
    final runner = FakePluginRunner()
      ..on(
        id,
        'music.search',
        (_, _) =>
            const RunOk('{"items":[{"id":"a","title":"Song","album":"New"}]}'),
      );
    late Future<void> refreshed;
    await StreamingRunClient(
      runner,
      refreshAlbums: (install, cards) =>
          refreshed = writer.refreshAlbums(install, cards),
    ).search(id, 'Song', aiOptions: null);
    await refreshed;
    expect((await db.select(db.tracks).getSingle()).album, 'New');
    expect(
      decodeCardRefs((await db.select(db.trackDetails).getSingle()).extraTags)
          .album,
      isNull,
    );
  });

  test(
    'favorites keep track albums and inherit missing ones across album pages',
    () async {
      final favorites = FavoritesRepository(db);
      Future<void> favorite(OnlineCard card) async {
        final ids = await writer.upsertCards(id, [card]);
        await favorites.setFavorite(ids, true);
      }

      final runner = FakePluginRunner()
        ..answerInOrder(id, 'music.album', [
          const RunOk(
            '{"info":{"title":"Record"},"tracks":[{"id":"a","title":"Song","album":"Original","albums":[{"id":"one","title":"Original"}]}],"next":"more"}',
          ),
          const RunOk('{"tracks":[{"id":"b","title":"Other"}]}'),
        ]);
      DetailState state = const DetailLoading();
      final loader = DetailLoader(
        client: OnlineBrowseClient(runner, InstallRunQueue(), () async => {}),
        scripts: DeclaredScripts(id, {'music.album': 'album.js'}),
        key: albumKey,
        readState: () => state,
        writeState: (s) => state = s,
        isMounted: () => true,
      );
      addTearDown(loader.dispose);
      loader.loadFirst();
      await loader.settled();
      final first = state as DetailLoaded;
      await favorite(first.rows.single);
      expect((await db.select(db.tracks).getSingle()).album, 'Original');
      loader.loadNext(first);
      await loader.settled();
      final last = (state as DetailLoaded).rows.last;
      await favorite(last);
      expect(
        (await db.select(db.tracks).get())
            .singleWhere((r) => r.locator == 'b')
            .album,
        'Record',
      );
      expect(last.album?.id, albumKey.id);
    },
  );
}
