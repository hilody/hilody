import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/domain/now_playing.dart';
import 'package:hilody/src/playback/data/db_song_speed_store.dart';
import 'package:hilody/src/playback/domain/replaced_queue.dart';
import 'package:hilody/src/playback/state/listen_recorder_provider.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/playback/state/player_controller.dart';
import 'package:hilody/src/playback/state/player_ready.dart';
import 'package:hilody/src/playback/state/saved_queue_recorder_provider.dart';

import '../../database/support/test_db.dart';
import '../../support/memory_settings_store.dart';
import '../support/controller_harness.dart';

void main() {
  late AppDatabase db;
  late List<TrackId> tracks;
  late ProviderContainer c;

  setUp(() async {
    db = openTestDb();
    final src = await addSource(db, root: '/music');
    await addMount(db, src, root: '/music');
    tracks = [
      for (var i = 0; i < 4; i++)
        TrackId(await addTrack(db, src, locator: 't$i.mp3')),
    ];
    c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      ],
    );
  });
  tearDown(() async {
    c.dispose();
    await pumpEventQueue();
    await db.close();
  });

  test('the providers are the real player, not the seeds', () async {
    expect(c.read(playbackCommandsProvider), isA<PlayerController>());
    expect(
      c.read(playbackCommandsProvider),
      same(c.read(playerControllerProvider)),
    );
    c.listen(nowPlayingProvider, (_, _) {});
    final now = await c.read(nowPlayingProvider.future);
    expect(now, NowPlaying.none);
    expect(c.read(hasCurrentTrackProvider), isFalse);
  });

  test('the controller records into the provider\'s recorder', () async {
    final rec = c.read(listenRecorderProvider);
    c.read(playerControllerProvider);
    c.invalidate(playerControllerProvider);
    await pumpEventQueue();
    expect(await rec.clearHistory(), 0, reason: 'the recorder outlives it');
  });

  test(
    'the commands work through the provider (silent engine under flutter test)',
    () async {
      c.listen(nowPlayingProvider, (_, _) {});
      await c
          .read(playerPhaseProvider.notifier)
          .attach(c.read(playerControllerProvider));
      await c
          .read(playbackCommandsProvider)
          .playTracks(tracks, startIndex: 1, context: ctx);
      await c.read(playerControllerProvider).settled();
      await pumpEventQueue();
      expect(c.read(isCurrentTrackProvider(tracks[1])), isTrue);
      expect(c.read(hasCurrentTrackProvider), isTrue);
      expect(c.read(isPlayingProvider), isTrue);
    },
  );

  test(
    'the player provider restores and writes the song speed table',
    () async {
      final speeds = DbSongSpeedStore(db);
      await speeds.set(tracks.first, 1.25);
      final player = c.read(playerControllerProvider);
      await player.playTracks(tracks, context: ctx);
      await player.settled();
      expect((await player.transport.first).speed, 1.25);
      await player.setSpeed(0.75);
      await player.flushPlayback();
      expect(await speeds.loadAll(), {tracks.first: 0.75});
    },
  );

  test('a track change notifies only the two tiles that change', () async {
    final seen = <int, int>{};
    for (final t in tracks) {
      c.listen(
        isCurrentTrackProvider(t),
        (_, _) => seen[t.value] = (seen[t.value] ?? 0) + 1,
      );
    }
    await c.read(nowPlayingProvider.future);
    await c.read(playbackCommandsProvider).playTracks(tracks, context: ctx);
    await pumpEventQueue();
    expect(seen, {tracks[0].value: 1});
    seen.clear();
    await c.read(playerControllerProvider).next();
    await pumpEventQueue();
    expect(seen, {tracks[0].value: 1, tracks[1].value: 1});
  });

  test('a rebuilt player still saves the queues it loses', () async {
    c.read(playerControllerProvider);
    c.invalidate(playerControllerProvider);
    final player = c.read(playerControllerProvider);
    await player.playTracks(tracks.sublist(0, 3), context: ctx);
    await player.clearQueue();
    await c.read(savedQueueRecorderProvider).idle;
    final rows = await db
        .customSelect("SELECT id FROM playlists WHERE kind = 'queue'")
        .get();
    expect(rows, hasLength(1));
  });

  test(
    'clearing the queue saves it; disposing the container stops saving',
    () async {
      final player = c.read(playerControllerProvider);
      final recorder = c.read(savedQueueRecorderProvider);
      Future<int> saved() async =>
          (await db
                  .customSelect("SELECT id FROM playlists WHERE kind = 'queue'")
                  .get())
              .length;

      await player.playTracks(tracks.sublist(0, 3), context: ctx);
      await player.clearQueue();
      await recorder.idle;
      expect(await saved(), 1);

      // The recorder stops with its container: an event arriving later is
      // ignored.
      c.dispose();
      recorder.onReplaced(
        ReplacedQueue(
          tracks: tracks.sublist(1, 4),
          userOrder: tracks.sublist(1, 4),
          context: ctx,
        ),
      );
      await recorder.idle;
      expect(await saved(), 1);
      // Rebuild a container so tearDown can dispose twice safely.
      c = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(db),
          settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        ],
      );
    },
  );
}
