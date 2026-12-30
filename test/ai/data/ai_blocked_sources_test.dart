import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/ai/domain/conversation/parts.dart';
import 'package:hilody/src/ai/domain/conversation/track_ref_snapshot.dart';
import 'package:hilody/src/ai/domain/hilody_chat_core.dart';
import 'package:hilody/src/ai/domain/tools/tool_env.dart';
import 'package:hilody/src/ai/domain/variables/chip_ref.dart';
import 'package:hilody/src/ai/domain/variables/chip_resolver.dart';
import 'package:hilody/src/ai/domain/variables/variable_catalog.dart';
import 'package:hilody/src/ai/domain/variables/variable_values.dart';
import 'package:hilody/src/ai/state/chat_providers.dart';
import 'package:hilody/src/ai/state/chat_send.dart';
import 'package:hilody/src/ai/state/tool_env_provider.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/playlists/playlist_repository.dart';
import 'package:hilody/src/library/domain/playlists/playlist_ids.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/state/track_search_provider.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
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

/// Every text of a song of a source kept from the AI has this word.
const _secret = 'secret';

/// The length of such a song, in ms: a number no local song has.
const _secretMs = 987654000;

/// Chip tracks by id alone, as the menus send a selection.
List<TrackRefSnapshot> snapshots(List<int> ids) => [
  for (final id in ids)
    TrackRefSnapshot(trackId: id, title: '', artist: '', album: null),
];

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

  void expectNothingSecret(String sent) {
    expect(sent.toLowerCase(), isNot(contains(_secret)));
    expect(sent, isNot(contains('${_secretMs ~/ 1000}')));
  }

  test('no tool of the registry answers with a blocked song', () async {
    final tools = container.read(aiToolRegistryProvider).all;
    final all = [open, hidden, unknown];
    final entries = (await playlists.loadPlaylist(mixUid))!.entries;
    final entryIds = [for (final e in entries) e.id];
    // A tool with a required argument must get its arguments here.
    final args = <String, List<Map<String, Object?>>>{
      'search_library': [
        {'query': 'secret'},
        {'query': 'shared'},
      ],
      'get_lyrics': [
        {'trackId': hidden},
        {'trackId': unknown},
      ],
      'get_track_info': [
        {'trackIds': all},
      ],
      'get_listening_stats': [
        {'range': 'all'},
      ],
      'get_playlist_tracks': [
        {'playlistId': mixId},
        {'playlistId': favoritesPlaylistId},
      ],
      'search_source': [
        {'query': 'x'},
      ],
      'browse_source': [
        {'page': 'related', 'trackId': hidden},
      ],
      'play_tracks': [
        {'trackIds': all},
        {
          'trackIds': [hidden],
        },
      ],
      'queue_tracks': [
        {'trackIds': all},
      ],
      'remove_from_queue': [
        {
          'entryIds': [1],
        },
      ],
      'create_playlist': [
        {'name': 'New', 'trackIds': all},
      ],
      'add_to_playlist': [
        {'playlistId': mixId, 'trackIds': all},
      ],
      'remove_from_playlist': [
        {'playlistId': mixId, 'entryIds': entryIds},
      ],
    };
    final sent = StringBuffer();
    final toolEnv = env();
    for (final tool in tools) {
      final required = tool.parameters['required'] as List? ?? const [];
      if (required.isNotEmpty) {
        expect(args, contains(tool.name), reason: 'declare its arguments');
      }
      for (final a in args[tool.name] ?? [const <String, Object?>{}]) {
        final preview = await tool.describe(a, toolEnv);
        final outcome = await tool.run(a, toolEnv);
        sent.writeln('${tool.name}: ${outcome.text}');
        for (final t in [
          ...?preview?.tracks,
          ...?outcome.done?.added,
          ...?outcome.done?.removed,
        ]) {
          sent.writeln('${t.title}|${t.artist}|${t.album}');
        }
      }
    }
    expectNothingSecret('$sent');
    expect('$sent', contains('Openword'));
  });

  test('the counts leave blocked songs out', () async {
    final run = container.read(aiToolRegistryProvider);
    final toolEnv = env();
    final overview = jsonDecode(
      (await run.byName('get_library_overview')!.run(const {}, toolEnv)).text,
    );
    expect(overview, containsPair('songs', 1));
    expect(overview, containsPair('albums', 1));
    expect(overview, containsPair('artists', 1));
    expect(overview, containsPair('totalDurationSec', 1));
    final lists = await toolEnv.playlists.list();
    expect({for (final p in lists) p.name: p.trackCount}.values, [1, 1]);
    final now = await toolEnv.playback.nowPlaying();
    expect((now.positionMs, now.durationMs), (0, null));
  });

  test('blocked songs are not counted in the queue', () async {
    final toolEnv = env();
    final tools = container.read(aiToolRegistryProvider);
    Future<Map<String, Object?>> run(String name) async =>
        jsonDecode((await tools.byName(name)!.run(const {}, toolEnv)).text)
            as Map<String, Object?>;

    // The loaded entry is the blocked one, ahead of the open one.
    final queue = await run('get_queue');
    expect(queue['total'], 1);
    expect(queue, isNot(contains('current')));
    // Under the entry id the player knows it by.
    expect((queue['items']! as List).single, startsWith('2|$open|'));
    final variable = await readVariable(AiVariable.queue, toolEnv);
    expect((variable as VariableFound).full, contains('length: 1'));
    expect(variable.full, isNot(contains('(unavailable)')));

    playing = (track: open, index: 1);
    container.invalidate(nowPlayingProvider);
    container.invalidate(queueViewProvider);
    final now = await run('get_now_playing');
    expect((now['queueIndex'], now['queueLength']), (0, 1));
    expect((await run('get_queue'))['current'], 0);
  });

  // Unlike `hidden`, this song shares no artist, album or genre with the open
  // one, so any of them showing up is a leak.
  test('the playing and queued song tells nothing of its own', () async {
    playing = (track: unknown, index: 2);
    container.invalidate(nowPlayingProvider);
    container.invalidate(queueViewProvider);
    final toolEnv = env();
    final tools = container.read(aiToolRegistryProvider);
    final sent = StringBuffer();
    for (final name in ['get_now_playing', 'get_queue']) {
      sent.writeln((await tools.byName(name)!.run(const {}, toolEnv)).text);
    }
    for (final variable in variableCatalog) {
      final read = await readVariable(variable, toolEnv);
      if (read is VariableFound) sent.writeln(read.full);
    }
    expectNothingSecret('$sent');
    expect('$sent', contains('Openword'));
  });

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

  Future<ChipResolution> chip(ChipRef ref) => ChipResolver(
    env: env(),
    scopes: container.read(chipScopeProvider),
    groupEnabled: (_) => true,
    varBypass: true,
  ).resolve(ref);

  String sentOf(ChipResolution r) => (r as ChipResolved).data.text;

  test('a chip of blocked songs only is refused as such', () async {
    final blockedOnly = [
      const ChipRef(kind: ChipKind.nowPlaying),
      ChipRef(
        kind: ChipKind.song,
        label: 'Secretword',
        tracks: snapshots([hidden]),
      ),
      ChipRef(kind: ChipKind.songs, tracks: snapshots([hidden, unknown])),
      ChipRef(
        kind: ChipKind.album,
        ref: AlbumKey('secretartist', 'secretalbum').encode(),
        label: 'Secretalbum',
      ),
      ChipRef(
        kind: ChipKind.artist,
        ref: ArtistKey('secretartist').encode(),
        label: 'Secretartist',
      ),
      const ChipRef(kind: ChipKind.genre, ref: 'secretgenre'),
      const ChipRef(kind: ChipKind.language, ref: 'fra'),
    ];
    for (final ref in blockedOnly) {
      final r = await chip(ref);
      expect(r, isA<ChipMissing>(), reason: ref.kind.name);
      expect((r as ChipMissing).notForAi, isTrue, reason: ref.kind.name);
    }
    final secretOnly = await playlists.createPlaylist(
      name: 'Only',
      tracks: [TrackId(hidden)],
    );
    final r = await chip(ChipRef(kind: ChipKind.playlist, ref: secretOnly));
    expect((r as ChipMissing).notForAi, isTrue);
  });

  test('a refused send says the chip is not for the AI', () async {
    final prepared = await prepareMessage(
      text: 'hi',
      chips: [const ChipPart(kind: ChipKind.genre, ref: 'secretgenre')],
      env: env(),
      scopes: container.read(chipScopeProvider),
      groupEnabled: (_) => true,
      varBypass: true,
      shortVersion: false,
    );
    final issues = (prepared.failure! as SendMissingData).issues;
    expect((issues.single as ChipUnavailable).notForAi, isTrue);
  });

  test('a mixed chip sends the other songs and counts only those', () async {
    final mixed = [
      ChipRef(kind: ChipKind.songs, tracks: snapshots([open, hidden])),
      // A selection cut before it got here: its label counts every song.
      ChipRef(
        kind: ChipKind.songs,
        label: '301',
        tracks: snapshots([open, hidden]),
      ),
      ChipRef(
        kind: ChipKind.album,
        ref: AlbumKey('shared', 'both').encode(),
        label: 'Both',
      ),
      ChipRef(
        kind: ChipKind.artist,
        ref: ArtistKey('shared').encode(),
        label: 'Shared',
      ),
      const ChipRef(kind: ChipKind.genre, ref: 'pop'),
      const ChipRef(kind: ChipKind.language, ref: 'eng'),
      ChipRef(kind: ChipKind.playlist, ref: mixUid),
    ];
    for (final ref in mixed) {
      final sent = sentOf(await chip(ref));
      expectNothingSecret(sent);
      expect(sent, contains('Openword'), reason: ref.kind.name);
      expect(sent, isNot(contains('301')));
      expect(sent, isNot(contains('total: 2')));
      expect(sent, isNot(contains('total: 3')));
    }
  });

  test('blocked songs take no place in a chip cut to its size', () async {
    for (var i = 0; i < 250; i++) {
      await song(
        blockedSource,
        'Aaa secret $i',
        artist: 'Big',
        album: 'Big',
        genre: 'Big',
        language: 'deu',
      );
    }
    for (var i = 0; i < 5; i++) {
      await song(
        local,
        'Zzz open $i',
        artist: 'Big',
        album: 'Big',
        genre: 'Big',
        language: 'deu',
      );
    }
    final sent = sentOf(
      await chip(const ChipRef(kind: ChipKind.genre, ref: 'big')),
    );
    expectNothingSecret(sent);
    expect(sent, contains('total: 5'));
    expect('Zzz open'.allMatches(sent), hasLength(5));
  });

  test('no variable is filled from a blocked song', () async {
    for (final variable in variableCatalog) {
      final read = await readVariable(variable, env());
      if (read is VariableFound) expectNothingSecret(read.full);
    }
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
