import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/app_database.dart';
import 'package:kanaru/src/library/data/browse/album_artist_queries.dart';
import 'package:kanaru/src/library/data/favorites_repository.dart';
import 'package:kanaru/src/online/data/run/install_run_queue.dart';
import 'package:kanaru/src/online/data/run/online_browse_client.dart';
import 'package:kanaru/src/online/data/run/streaming_run_client.dart';
import 'package:kanaru/src/online/data/tracks/card_refs.dart';
import 'package:kanaru/src/online/data/tracks/online_track_writer.dart';
import 'package:kanaru/src/online/domain/contract/declared_scripts.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/actions/online_favorite.dart';
import 'package:kanaru/src/online/state/detail/detail_loader.dart';
import 'package:kanaru/src/online/state/detail/detail_state.dart';
import 'package:kanaru/src/plugins/data/run/run_cancel.dart';
import 'package:kanaru/src/plugins/data/store/plugin_rows.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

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
          'album',
          (_, _) => const RunOk(
            '{"title":"Record","tracks":[{"id":"a","title":"Song"},{"id":"b","title":"Other","album":"Original","albums":[{"id":"one","title":"Original"}]},{"id":"queue","title":"Queued"},{"id":"new","title":"New"}]}',
          ),
        );
      final client = OnlineBrowseClient(
        runner,
        InstallRunQueue(),
        () async => {},
        refreshAlbums: writer.refreshAlbums,
      );
      Future<void> browse() async {
        await client.album(
          DeclaredScripts(id, {'album': 'album.js'}),
          'record',
          cancel: RunCancel(),
        );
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
        'search',
        (_, _) =>
            const RunOk('{"items":[{"id":"a","title":"Song","album":"New"}]}'),
      );
    await StreamingRunClient(
      runner,
      refreshAlbums: writer.refreshAlbums,
    ).search(id, 'Song');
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
      final favorite = OnlineFavoriteAction(writer, FavoritesRepository(db));
      final runner = FakePluginRunner()
        ..answerInOrder(id, 'album', [
          const RunOk(
            '{"info":{"title":"Record"},"tracks":[{"id":"a","title":"Song","album":"Original","albums":[{"id":"one","title":"Original"}]}],"next":"more"}',
          ),
          const RunOk('{"tracks":[{"id":"b","title":"Other"}]}'),
        ]);
      DetailState state = const DetailLoading();
      final loader = DetailLoader(
        client: OnlineBrowseClient(runner, InstallRunQueue(), () async => {}),
        scripts: DeclaredScripts(id, {'album': 'album.js'}),
        key: albumKey,
        readState: () => state,
        writeState: (s) => state = s,
        isMounted: () => true,
      );
      addTearDown(loader.dispose);
      loader.loadFirst();
      await loader.settled();
      final first = state as DetailLoaded;
      await favorite.set(id, first.rows.single, favorite: true);
      expect((await db.select(db.tracks).getSingle()).album, 'Original');
      loader.loadNext(first);
      await loader.settled();
      final last = (state as DetailLoaded).rows.last;
      await favorite.set(id, last, favorite: true);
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
