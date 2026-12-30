import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/ai/domain/variables/chip_scope.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/ai/state/tool_env_provider.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/playlists/playlist_repository.dart';
import 'package:hilody/src/library/domain/playlists/playlist_ids.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/state/track_search_provider.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/queue_state.dart';
import 'package:hilody/src/playback/state/playback_position_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/queue_view_provider.dart';

import '../../database/support/test_db.dart';
import '../../library/search/search_test_support.dart';
import '../../support/memory_settings_store.dart';
import '../domain/tools/fake_tool_env.dart';

/// The length of such a song, in ms: a number no local song has.
const _secretMs = 987654000;

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late PlaylistRepository playlists;
  late int local;
  late int blockedSource;
  late int open;
  late int hidden;
  late ({int track, int index}) playing;
  late int unknown;
  late String mixUid;
  late int mixId;

  Future<int> song(
    int source,
    String title, {
    required String artist,
    required String album,
    required String genre,
    required String language,
    int durationMs = 1000,
  }) async {
    final id = await addSearchTrack(
      db,
      source,
      locator: '$title.flac',
      title: title,
      artist: artist,
      album: album,
    );
    await (db.update(db.tracks)..where((t) => t.id.equals(id))).write(
      TracksCompanion(
        albumArtistKey: Value(artist.toLowerCase()),
        albumTitleKey: Value(album.toLowerCase()),
        language: Value(language),
        durationMs: Value(durationMs),
      ),
    );
    await db
        .into(db.trackArtists)
        .insert(
          TrackArtistsCompanion.insert(
            trackId: id,
            artistKey: artist.toLowerCase(),
            artistName: artist,
            position: 0,
          ),
        );
    await db
        .into(db.trackGenres)
        .insert(
          TrackGenresCompanion.insert(
            trackId: id,
            genreKey: genre.toLowerCase(),
            genreName: genre,
            position: 0,
          ),
        );
    return id;
  }

  setUp(() async {
    db = openTestDb();
    addTearDown(db.close);
    playlists = PlaylistRepository(db);
    local = await addSource(db, uid: 'local');
    blockedSource = await addSource(db, uid: 'blocked', kind: 'webdav');
    final mystery = await addSource(db, uid: 'mystery', kind: 's3');
    // The local song shares its album, artist, genre and language with the
    // blocked ones, so that each group chip is a mixed one.
    open = await song(
      local,
      'Openword',
      artist: 'Shared',
      album: 'Both',
      genre: 'Pop',
      language: 'eng',
    );
    hidden = await song(
      blockedSource,
      'Secretword',
      artist: 'Shared',
      album: 'Both',
      genre: 'Pop',
      language: 'eng',
      durationMs: _secretMs,
    );
    unknown = await song(
      mystery,
      'Secretother',
      artist: 'Secretartist',
      album: 'Secretalbum',
      genre: 'Secretgenre',
      language: 'fra',
      durationMs: _secretMs,
    );
    mixUid = await playlists.createPlaylist(
      name: 'Mix',
      tracks: [
        for (final id in [open, hidden, unknown]) TrackId(id),
      ],
    );
    mixId = (await playlists.listWritable())
        .firstWhere((p) => p.uid == mixUid)
        .id;
    await playlists.addToPlaylists(
      tracks: [TrackId(open), TrackId(hidden)],
      playlistUids: [PlaylistUids.favorites],
    );
    playing = (track: hidden, index: 0);
    for (final (i, id) in [open, hidden, unknown].indexed) {
      await addPlay(db, id, playedAt: 1000 + i);
    }
    container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        nowPlayingProvider.overrideWith(
          (ref) => Stream.value(
            NowPlaying(
              entryId: playing.index + 1,
              trackId: TrackId(playing.track),
              playing: true,
              index: playing.index,
              length: 3,
            ),
          ),
        ),
        playbackPositionProvider.overrideWith(
          (ref) => Stream.value(
            const PlaybackPosition(
              entryId: 1,
              position: Duration(milliseconds: _secretMs),
              duration: Duration(milliseconds: _secretMs),
            ),
          ),
        ),
        queueViewProvider.overrideWith(
          (ref) => Stream.value(
            QueueView(
              items: [
                QueueItem(entryId: 1, trackId: TrackId(hidden), sortKey: 'a'),
                QueueItem(entryId: 2, trackId: TrackId(open), sortKey: 'b'),
                QueueItem(entryId: 3, trackId: TrackId(unknown), sortKey: 'c'),
              ],
              current: playing.index,
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    // The app's player views listen to these all along.
    container
      ..listen(nowPlayingProvider, (_, _) {})
      ..listen(playbackPositionProvider, (_, _) {})
      ..listen(queueViewProvider, (_, _) {});
  });

  /// The app's env; only what would drive the player, run a plugin or read a
  /// lyrics file is faked. The fake lyrics hold the secret word.
  ToolEnv env() {
    final real = container.read(Provider((ref) => buildToolEnv(ref)));
    return ToolEnv(
      library: real.library,
      playback: real.playback,
      lyrics: FakeLyrics(
        const LyricsFound(lines: ['secretline'], synced: false),
      ),
      history: real.history,
      playlists: real.playlists,
      playbackWrite: FakePlaybackWrite()
        ..entries = [QueueEntryRef(entryId: 1, trackId: hidden)],
      playlistsWrite: real.playlistsWrite,
      sources: FakeSources(),
      aiFilter: real.aiFilter,
    );
  }

  test('the env carries the configured source filter', () async {
    final real = container.read(Provider((ref) => buildToolEnv(ref)));
    expect(await real.aiFilter.blockedOf([open, hidden, unknown]), {
      hidden,
      unknown,
    });
  });

  test('search and details give no blocked song', () async {
    final library = env().library;
    final none = await library.search('secret', offset: 0, limit: 10);
    expect(none.total, 0);
    expect(none.rows, isEmpty);
    final shared = await library.search('shared', offset: 0, limit: 10);
    expect([for (final t in shared.rows) t.id], [open]);
    final details = await library.details([open, hidden, unknown]);
    expect([for (final d in details.found) d.row.id], [open]);
    expect(details.absent, [hidden, unknown]);
  });

  test('the queue leaves blocked songs out', () async {
    final queue = await env().playback.queue();
    // Under the entry id the player knows it by.
    expect([for (final i in queue.items) (i.entryId, i.trackId)], [(2, open)]);
    expect(queue.current, isNull);

    playing = (track: open, index: 1);
    container.invalidate(nowPlayingProvider);
    container.invalidate(queueViewProvider);
    expect((await env().playback.queue()).current, 0);
  });

  test('the playing song is counted as the queue tells it', () async {
    playing = (track: open, index: 1);
    container.invalidate(nowPlayingProvider);
    container.invalidate(queueViewProvider);
    final now = await env().playback.nowPlaying();
    expect((now.index, now.length), (0, 1));
  });

  test('a playlist gives no blocked entry', () async {
    final playlistsPort = env().playlists;
    for (final id in [mixId, favoritesPlaylistId]) {
      final held = (await playlistsPort.entries(id))!;
      expect([for (final e in held.entries) e.track.id], [open]);
    }
  });

  test('a scope of blocked songs only is refused as such', () async {
    await expectLater(
      container
          .read(chipScopeProvider)
          .scopeTracks(ChipKind.genre, 'secretgenre'),
      throwsA(isA<ChipNotForAi>()),
    );
  });

  test('a mixed scope gives and counts the other songs only', () async {
    final scope = await container
        .read(chipScopeProvider)
        .scopeTracks(ChipKind.genre, 'pop');
    expect(scope!.total, 1);
    expect([for (final t in scope.rows) t.id], [open]);
  });

  test('the counts leave blocked songs out', () async {
    final toolEnv = env();
    final totals = await toolEnv.library.overview();
    expect(
      (totals.songs, totals.albums, totals.artists, totals.totalDurationMs),
      (1, 1, 1, 1000),
    );
    final lists = await toolEnv.playlists.list();
    expect({for (final p in lists) p.name: p.trackCount}.values, [1, 1]);
    final now = await toolEnv.playback.nowPlaying();
    expect((now.positionMs, now.durationMs), (0, null));
  });

  // Unlike `hidden`, this song shares no artist, album or genre with the open
  // one, so any of them showing up is a leak.
  test('a blocked song leaves no gap in the ranks', () async {
    // The blocked songs are played more than the open one.
    for (final id in [hidden, hidden, unknown]) {
      await addPlay(db, id, playedAt: 2000);
    }
    final top = await env().history.mostPlayed(
      StatsRange.all,
      offset: 0,
      limit: 10,
    );
    expect(top.rows.map((r) => (r.track.id, r.rank)), [(open, 1)]);
  });

  test('the AI lookup and search skip a source kept from the AI', () async {
    final ids = [hidden, unknown, open];
    final found = await container.read(aiTrackLookupProvider).playableOf(ids);
    expect(found.visible.map((t) => t.id.value), [open]);
    expect(found.absent, [hidden, unknown]);
    final search = await container
        .read(aiTrackSearchProvider)
        .searchTracks('secretword');
    expect(search.total, 0);
    expect(search.rows, isEmpty);
    // The library's own lookups still see them.
    final own = await container.read(trackLookupProvider).visibleOf(ids);
    expect(own.visible, hasLength(3));
  });
}
