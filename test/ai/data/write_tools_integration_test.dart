import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/tool_env_impl.dart';
import 'package:hilody/src/ai/data/tool_env_write.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/library_overview_query.dart';
import 'package:hilody/src/library/data/playlists/playlist_repository.dart';
import 'package:hilody/src/library/data/search/track_lookup_query.dart';
import 'package:hilody/src/library/data/search/track_search_query.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/track_info_rows.dart';

import '../../database/support/test_db.dart';
import '../../library/search/search_test_support.dart';
import '../../playback/support/controller_harness.dart';
import '../domain/tools/fake_tool_env.dart';

void main() {
  group('playlists on a real store', () {
    late AppDatabase db;
    late int source;
    late PlaylistRepository store;
    late ToolEnv env;

    setUp(() async {
      db = openTestDb();
      addTearDown(db.close);
      source = await addSource(db, uid: 'src-write');
      store = PlaylistRepository(db);
      final lookup = TrackLookupQuery(db);
      env = ToolEnv(
        library: LibraryPortImpl(
          trackSearch: TrackSearchQuery(db),
          trackLookup: lookup,
          trackInfos: (ids) => loadTrackInfos(db, ids),
          overviewReader: LibraryOverviewQuery(db),
        ),
        playback: FakePlayback(),
        lyrics: FakeLyrics(const LyricsAbsent('none')),
        history: FakeHistory(),
        playlists: PlaylistsPortImpl(store: store, lookup: lookup),
        playbackWrite: FakePlaybackWrite(),
        playlistsWrite: PlaylistsWritePortImpl(store: store),
        sources: FakeSources(),
      );
    });

    Future<int> track(String title, {String status = 'present'}) =>
        addSearchTrack(
          db,
          source,
          locator: '$title.flac',
          title: title,
          status: status,
        );

    test('user removes 2 of 5 entries before Allow -> done lists 3', () async {
      final ids = [for (var i = 0; i < 5; i++) await track('Song $i')];
      final uid = await store.createPlaylist(
        name: 'Five',
        tracks: [for (final id in ids) TrackId(id)],
      );
      final detail = (await store.loadPlaylist(uid))!;
      final entryIds = [for (final e in detail.entries) e.id];

      // The user removes two entries while the card waits.
      await store.removeEntriesNow(uid, [
        detail.entries[0].uid,
        detail.entries[1].uid,
      ]);

      final done = (await env.playlistsWrite.removeEntries(
        detail.summary.id,
        entryIds,
      ))!;
      expect(done.removed.map((e) => e.trackId), ids.sublist(2));
      expect(done.removed.map((e) => e.entryId), entryIds.sublist(2));
      expect((await store.loadPlaylist(uid))!.entries, isEmpty);
    });

    test('remove_from_playlist on a saved queue id fails', () async {
      final t = await track('Queued');
      await addPlaylist(db, kind: 'queue', uid: 'q1', name: 'Saved queue');
      final saved = (await db.select(db.playlists).get()).single;
      expect(await env.playlistsWrite.removeEntries(saved.id, [t]), isNull);
    });

    test('add to Favorites before any favorite exists', () async {
      final a = await track('Fav A');
      final b = await track('Fav B');
      final hidden = await track('Fav hidden', status: 'hidden');
      final savable = await env.library.savableOf([a, b, hidden]);
      expect(savable.absent, [hidden]);
      final first = (await env.playlistsWrite.add(favoritesPlaylistId, [
        a,
        b,
      ]))!;
      expect(first.addedTrackIds, [a, b]);
      final favorites = (await store.loadPlaylist(
        (await store.resolvePlaylistIds([favoritesPlaylistId])).values.single,
      ))!;
      expect(favorites.entries.map((e) => e.info.id.value), [a, b]);

      // A second call finds both already there.
      final again = (await env.playlistsWrite.add(favoritesPlaylistId, [
        a,
        b,
      ]))!;
      expect(again.addedTrackIds, isEmpty);
      expect(again.skipped, 2);

      // One song held, one new: only the new one is reported as added.
      final c = await track('Fav C');
      final partly = (await env.playlistsWrite.add(favoritesPlaylistId, [
        a,
        c,
      ]))!;
      expect(partly.addedTrackIds, [c]);
      expect(partly.skipped, 1);
    });

    test('create_playlist returns the id list_playlists shows', () async {
      final a = await track('Created');
      final made = await env.playlistsWrite.create('Fresh', [a]);
      final writable = await store.listWritable();
      expect(writable.singleWhere((p) => p.name == 'Fresh').id, made.id);
    });

    test(
      'add_to_playlist with a remote non-Library id promotes it to lib = 1 '
      'and increments the Library count; excluded local id is refused',
      () async {
        final local = await track('Local');
        final excluded = await track('Excluded');
        await db.customStatement(
          'UPDATE tracks SET excluded_at = 1000 WHERE id = ?',
          [excluded],
        );
        final pluginSrc = await addSource(
          db,
          kind: SourceKind.plugin,
          uid: 'src-plugin',
          name: 'YouTube',
        );
        final remote = await addSearchTrack(
          db,
          pluginSrc,
          locator: 'yt-1',
          title: 'Online Song',
          status: TrackStatus.remote,
        );
        final beforeRow = await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(remote))).getSingle();
        expect(beforeRow.inLibrary, 0);
        expect(beforeRow.lib, 0);
        final beforeCount = (await env.library.overview()).songs;
        expect(beforeCount, 1);

        final uid = await store.createPlaylist(
          name: 'Online Mix',
          tracks: [TrackId(local)],
        );
        final playlistId = (await store.loadPlaylist(uid))!.summary.id;

        final savable = await env.library.savableOf([remote, excluded]);
        expect(savable.visible.map((t) => t.id), [remote]);
        expect(savable.absent, [excluded]);
        expect(savable.newToLibrary, 1);

        final added = (await env.playlistsWrite.add(playlistId, [remote]))!;
        expect(added.addedTrackIds, [remote]);

        final afterRow = await (db.select(
          db.tracks,
        )..where((t) => t.id.equals(remote))).getSingle();
        expect(afterRow.inLibrary, 1);
        expect(afterRow.lib, 1);
        final afterCount = (await env.library.overview()).songs;
        expect(afterCount, beforeCount + 1);

        // Excluded local id alone is refused.
        final refused = await env.library.savableOf([excluded]);
        expect(refused.visible, isEmpty);
      },
    );

    test(
      'a failing read-back after create does not undo or repeat it',
      () async {
        final a = await track('Once');
        final port = PlaylistsWritePortImpl(store: _FlakyStore(db));
        final made = await port.create('Once', [a]);
        expect(made.id, isNull);
        expect(made.count, 1);
        final all = await db.select(db.playlists).get();
        expect(all.where((p) => p.name == 'Once'), hasLength(1));
      },
    );
  });

  group('queue on the real player', () {
    late Harness h;

    setUp(() async {
      h = await Harness.create();
      await h.play();
      await h.settle();
    });
    tearDown(() => h.close());

    test('player undo token unchanged after AI removal', () async {
      final items = h.c.queueState.items;
      final token = await h.c.remove({items[5].entryId});
      expect(token, isNotNull);

      final port = PlaybackWritePortImpl(
        playTracks: h.c.playTracksForTool,
        playNext: h.c.playNext,
        enqueue: h.c.enqueue,
        removeQueueEntries: h.c.removeEntriesForTool,
        queueIsEmpty: () => h.c.queueState.items.isEmpty,
      );
      final removed = await port.removeEntries([items[2].entryId]);
      expect(removed.single.trackId, items[2].trackId.value);
      await h.settle();

      // The user's own undo still brings their entry back.
      await h.c.undo(token!);
      await h.settle();
      final left = [for (final i in h.c.queueState.items) i.entryId];
      expect(left, contains(items[5].entryId));
      expect(left, isNot(contains(items[2].entryId)));
    });
  });
}

/// A store whose read-back after a create fails.
class _FlakyStore extends PlaylistRepository {
  _FlakyStore(super.db);

  @override
  Future<List<WritablePlaylist>> listWritable() =>
      Future.error(StateError('db went away'));
}
