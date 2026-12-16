import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/playback/data/db_song_speed_store.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';

import '../support/controller_harness.dart';

void main() {
  late Harness h;
  Future<void> start({bool ownA = false, bool ownB = false}) async {
    h = await Harness.create(
      tracks: 3,
      prepare: (h) async {
        await h.settings.write(speedSetting.key, 1.25);
        final store = DbSongSpeedStore(h.db);
        if (ownA) await store.set(h.tracks[0], 0.75);
        if (ownB) await store.set(h.tracks[1], 1.5);
      },
    );
    addTearDown(h.close);
    await h.play();
    await h.settle();
  }

  Future<void> advance() async {
    h.engine.emit(EngineAdvanced(h.engine.nexts.last!.token));
    await h.settle();
  }

  for (final ownA in [false, true]) {
    for (final ownB in [false, true]) {
      group('own speeds A=$ownA B=$ownB', () {
        final a = ownA ? 0.75 : 1.25;
        final b = ownB ? 1.5 : 1.25;

        Future<void> check(int index) async {
          await h.settle();
          final speed = [a, b, 1.25][index];
          final transport = await h.c.transport.first;
          expect(h.c.queueState.currentItem!.trackId, h.tracks[index]);
          expect(transport.speed, speed);
          expect(transport.ownSpeed, [ownA, ownB, false][index]);
          expect(transport.generalSpeed, 1.25);
          expect(h.engine.heardSpeed, speed);
        }

        setUp(() async {
          await start(ownA: ownA, ownB: ownB);
          await check(0);
          expect(h.engine.speedAtLoad.single, a);
          expect(h.engine.loads.single.speed, a);
          expect(h.engine.nexts.single!.speed, b);
        });

        test('gapless advance and skip', () async {
          await advance();
          await check(1);
          expect(h.engine.speeds.last, b);
          expect(h.engine.followingSpeeds.last, 1.25);
          expect(h.engine.nextSpeed, 1.25);
          await h.c.previous();
          await check(0);
          await h.c.next();
          await check(1);
          expect(h.engine.loads.last.speed, b);
        });

        test('natural end when mpv did not append the next', () async {
          h.engine.emit(EngineEnded(h.loadedToken));
          await check(1);
          expect(h.engine.loads.last.speed, b);
        });

        test('repeat one, counted repeat and return to B', () async {
          await h.c.setRepeat(RepeatMode.one);
          await h.settle();
          expect(h.engine.nextSpeed, a);
          await advance();
          await check(0);
          await h.c.setRepeatTimes(1);
          await h.settle();
          expect(h.engine.nextSpeed, a);
          await advance();
          await check(0);
          expect(h.engine.nextSpeed, b);
          await advance();
          await check(1);
        });

        test('shuffle hands over the song in play order', () async {
          await h.c.setShuffle(true);
          await h.settle();
          final i = h.order()[1];
          expect(h.engine.nextSpeed, [a, b, 1.25][i]);
          await advance();
          await check(i);
        });

        test('removing current and undo', () async {
          final undo = await h.c.remove({h.loadedToken.entryId});
          await check(1);
          await h.c.undo(undo!);
          await check(0);
          expect(h.engine.nextSpeed, b);
        });

        test('restore sets both file speeds before playback', () async {
          await h.c.flushPlayback();
          await h.restart();
          await check(0);
          expect(h.engine.lastLoadPlay, isFalse);
          expect(h.engine.loads.single.speed, a);
          expect(h.engine.nextSpeed, b);
        });
      });
    }
  }

  test(
    'race: a key after mpv moved but before EngineAdvanced belongs to A',
    () async {
      await start(ownA: true, ownB: true);
      h.engine.heardSpeed = h.engine.nextSpeed;
      await h.c.changeSpeedBy(1);
      expect(h.engine.heardSpeed, 0.8);
      await advance();
      expect(h.engine.heardSpeed, 1.5);
      expect(h.engine.speeds, [0.75, 0.8, 1.5]);
      await h.c.flushPlayback();
      expect(await DbSongSpeedStore(h.db).loadAll(), {
        h.tracks.first: 0.8,
        h.tracks[1]: 1.5,
      });
    },
  );

  test(
    'a general setting change retargets B while A keeps its speed',
    () async {
      await start(ownA: true);
      await h.settings.write(speedSetting.key, 2.0);
      await h.settle();
      expect(h.engine.heardSpeed, 0.75);
      expect(h.engine.nextSpeed, 2);
      expect((await h.c.transport.first).generalSpeed, 2);
      await advance();
      expect(h.engine.heardSpeed, 2);
    },
  );

  test(
    'late slider release and switch cannot change B or the setting',
    () async {
      await start();
      final a = h.loadedToken.entryId;
      await advance();
      final before = h.engine.speeds.length;
      await h.c.setSpeed(2, forEntry: a);
      await h.c.setSongSpeed(h.tracks.first, on: true);
      expect(h.engine.speeds, hasLength(before));
      expect(readSetting(h.settings, speedSetting), 1.25);
      expect((await h.c.transport.first).ownSpeed, isFalse);
      await h.c.flushPlayback();
      expect(await DbSongSpeedStore(h.db).loadAll(), isEmpty);
    },
  );

  test(
    'both entries of one song agree, even after an old slider release',
    () async {
      await start();
      final id = h.tracks.first;
      await h.c.playTracks([id, id], context: ctx);
      await h.settle();
      final entry = h.loadedToken.entryId;
      await h.c.setSongSpeed(id, on: true);
      await h.c.setSpeed(1.75, forEntry: entry);
      expect(h.engine.nextSpeed, 1.75);
      await advance();
      await h.c.setSpeed(2, forEntry: entry);
      expect((await h.c.transport.first).speed, 1.75);
      expect(h.engine.heardSpeed, 1.75);
    },
  );

  test('transport distinguishes ownership, general speed and silence hold', () {
    const base = TransportView();
    expect({
      base,
      const TransportView(ownSpeed: true),
      const TransportView(generalSpeed: 1.5),
      const TransportView(silenceHeld: true),
      const TransportView(speed: 1.5),
    }, hasLength(5));
  });
}
