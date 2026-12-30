import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/data/tool_env_impl.dart';
import 'package:hilody/src/ai/data/tool_env_write.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/history/history_repository.dart';
import 'package:hilody/src/library/data/library_overview_query.dart';
import 'package:hilody/src/library/data/playlists/playlist_repository.dart';
import 'package:hilody/src/library/data/search/track_lookup_query.dart';
import 'package:hilody/src/library/data/search/track_search_query.dart';
import 'package:hilody/src/library/domain/overview/library_overview.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/track_info_rows.dart';

import '../../database/support/test_db.dart';
import '../../library/search/search_test_support.dart';
import '../domain/tools/fake_tool_env.dart';

class _FixedOverview implements LibraryOverviewReader {
  @override
  Future<LibraryOverview> read() async => const LibraryOverview(
    songs: 11,
    albums: 22,
    artists: 33,
    playlists: 44,
    totalDurationMs: 55000,
  );
}

void main() {
  late AppDatabase db;
  late int source;
  late PlaylistRepository playlists;
  late ToolEnv env;
  var recording = true;
  final now = DateTime(2026, 11, 20, 12);

  setUp(() async {
    recording = true;
    db = openTestDb();
    addTearDown(db.close);
    source = await addSource(db, uid: 'src-tools');
    playlists = PlaylistRepository(db);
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
      history: HistoryPortImpl(
        store: HistoryRepository(db),
        lookup: lookup,
        enabled: () async => recording,
        now: () => now,
      ),
      playlists: PlaylistsPortImpl(store: playlists, lookup: lookup),
      playbackWrite: FakePlaybackWrite(),
      playlistsWrite: PlaylistsWritePortImpl(store: playlists),
      sources: FakeSources(),
    );
  });

  Future<int> track(
    String title, {
    String? artist,
    String status = 'present',
  }) => addSearchTrack(
    db,
    source,
    locator: '$title.flac',
    title: title,
    artist: artist,
    status: status,
  );

  test('LibraryPortImpl.details reads the infos in one batch', () async {
    final ids = [await track('A'), await track('B')];
    var reads = 0;
    final port = LibraryPortImpl(
      trackSearch: TrackSearchQuery(db),
      trackLookup: TrackLookupQuery(db),
      trackInfos: (ids) {
        reads++;
        return loadTrackInfos(db, ids);
      },
      overviewReader: LibraryOverviewQuery(db),
    );

    final r = await port.details(ids);

    expect(r.found.map((d) => d.row.title), ['A', 'B']);
    expect(reads, 1);
  });

  test('LibraryPortImpl.overview maps every total to its own field', () async {
    final port = LibraryPortImpl(
      trackSearch: TrackSearchQuery(db),
      trackLookup: TrackLookupQuery(db),
      trackInfos: (ids) => loadTrackInfos(db, ids),
      overviewReader: _FixedOverview(),
    );
    final t = await port.overview();
    expect(t.songs, 11);
    expect(t.albums, 22);
    expect(t.artists, 33);
    expect(t.playlists, 44);
    expect(t.totalDurationMs, 55000);
  });

  test('get_track_info of a hidden track returns not found', () async {
    final shown = await track('Shown', artist: 'Ann');
    final hidden = await track('Hidden', status: 'hidden');
    final missing = await track('Gone', status: 'missing');
    final r = await env.library.details([shown, hidden, missing, 9999]);
    final row = r.found.single.row;
    expect((row.id, row.title, row.artist), (shown, 'Shown', 'Ann'));
    expect(r.absent, [hidden, missing, 9999]);
  });

  test('search_library returns visible tracks only', () async {
    final a = await track('Moon river');
    await track('Moon hidden', status: 'hidden');
    await track('Moon gone', status: 'missing');
    final r = await env.library.search('moon', offset: 0, limit: 10);
    expect(r.total, 1);
    expect(r.rows.map((t) => (t.id, t.title)), [(a, 'Moon river')]);
  });

  test('list_playlists excludes saved queues and mood playlists, includes '
      'Favorites id 0', () async {
    final t = await track('One');
    await playlists.createPlaylist(name: 'Mine', tracks: [TrackId(t)]);
    await addPlaylist(db, kind: 'queue', uid: 'q1', name: 'Saved queue');
    await addPlaylist(
      db,
      kind: 'mood',
      nameKey: 'calm',
      uid: 'm1',
      name: 'Calm',
    );
    final r = await env.playlists.list();
    expect(r, hasLength(2));
    expect(
      (r.first.id, r.first.name, r.first.trackCount),
      (favoritesPlaylistId, 'Favorites', 0),
    );
    expect((r[1].name, r[1].trackCount), ('Mine', 1));
  });

  test(
    'get_playlist_tracks leaves out hidden tracks and gives entry ids',
    () async {
      final a = await track('Alpha');
      final b = await track('Beta');
      final uid = await playlists.createPlaylist(
        name: 'P',
        tracks: [TrackId(a), TrackId(b)],
      );
      await db.customStatement(
        "UPDATE tracks SET status = 'hidden' WHERE id = ?",
        [b],
      );
      final detail = (await playlists.loadPlaylist(uid))!;
      final r = (await env.playlists.entries(detail.summary.id))!;
      expect(r.entries.map((e) => (e.entryId, e.track.id, e.track.title)), [
        (detail.entries.first.id, a, 'Alpha'),
      ]);
    },
  );

  test('get_playlist_tracks of a saved queue id is not found', () async {
    final id = await addPlaylist(db, kind: 'queue', uid: 'q2');
    expect(await env.playlists.entries(id), isNull);
  });

  test('Favorites (id 0) reads before any favorite exists', () async {
    final r = (await env.playlists.entries(favoritesPlaylistId))!;
    expect(r.entries, isEmpty);
  });

  test(
    'get_listening_stats drops hidden songs and respects the switch',
    () async {
      final a = await track('Often');
      final b = await track('Secret', status: 'hidden');
      final at = now.subtract(const Duration(days: 2)).millisecondsSinceEpoch;
      for (var i = 0; i < 3; i++) {
        await addPlay(db, a, playedAt: at + i);
      }
      for (var i = 0; i < 5; i++) {
        await addPlay(db, b, playedAt: at + 10 + i);
      }
      final r = await env.history.mostPlayed(
        StatsRange.days7,
        offset: 0,
        limit: 10,
      );
      expect(r.rows.map((x) => (x.rank, x.track.id, x.plays)), [(2, a, 3)]);
      // Totals count visible songs only: the hidden song's 5 plays stay out.
      expect((r.songs, r.plays), (1, 3));

      recording = false;
      expect(await env.history.isRecording(), isFalse);
    },
  );
}
