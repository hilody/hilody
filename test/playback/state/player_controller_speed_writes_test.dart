import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/playback/data/db_song_speed_store.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/domain/song_speed_store.dart';
import 'package:logging/logging.dart';

import '../support/controller_harness.dart';

class _Store implements SongSpeedStore {
  final rows = <TrackId, double>{};
  final writes = <(TrackId, double?)>[];
  Completer<void>? gate;
  bool fail = false;

  @override
  Future<Map<TrackId, double>> loadAll() async {
    if (fail) throw StateError('read failed');
    return Map.of(rows);
  }

  @override
  Future<bool> set(TrackId id, double speed) async {
    writes.add((id, speed));
    await gate?.future;
    if (fail) return false;
    rows[id] = speed;
    return true;
  }

  @override
  Future<bool> clear(TrackId id) async {
    writes.add((id, null));
    await gate?.future;
    if (fail) return false;
    rows.remove(id);
    return true;
  }
}

void main() {
  test(
    'turning on restores general and sends only the heard speed once',
    () async {
      final h = await Harness.create();
      addTearDown(h.close);
      await h.play();
      await h.settle();
      await h.c.setSpeed(1.5);
      final base = h.engine.speeds.length;
      final id = h.tracks.first;
      await h.c.setSongSpeed(id, on: true, restoreGeneral: 1.25);
      expect(readSetting(h.settings, speedSetting), 1.25);
      expect(h.engine.speeds.skip(base), [1.5]);
      await h.settle();
      await h.c.flushPlayback();
      expect(await DbSongSpeedStore(h.db).loadAll(), {id: 1.5});
      expect(h.engine.speeds.skip(base), [1.5], reason: 'setting echo');
    },
  );

  test(
    'on captures the setting, edits survive restore, off works paused',
    () async {
      final h = await Harness.create();
      addTearDown(h.close);
      final store = DbSongSpeedStore(h.db);
      final id = h.tracks.first;
      await h.c.setSpeed(1.25);
      await h.c.setSongSpeed(id, on: true);
      await h.c.flushPlayback();
      expect(await store.loadAll(), isEmpty, reason: 'no current song');
      await h.play();
      await h.settle();
      await h.c.setSongSpeed(id, on: true);
      await h.c.flushPlayback();
      expect(await store.loadAll(), {id: 1.25});
      expect((await h.c.transport.first).ownSpeed, isTrue);
      await h.c.setSpeed(1.48);
      await h.c.changeSpeedBy(1);
      await h.c.flushPlayback();
      expect(await store.loadAll(), {id: 1.55});
      await h.restart();
      await h.settle();
      expect(h.engine.loads.single.speed, 1.55);
      await h.c.setSongSpeed(id, on: false);
      await h.c.flushPlayback();
      expect(h.c.intent, PlayIntent.paused);
      expect(h.engine.heardSpeed, 1.25);
      expect((await h.c.transport.first).ownSpeed, isFalse);
      expect(readSetting(h.settings, speedSetting), 1.25);
      expect(await store.loadAll(), isEmpty);
    },
  );

  test('a blocked write allows pause, flush waits and off wins', () async {
    final store = _Store()..gate = Completer<void>();
    final h = await Harness.create(songSpeeds: store);
    addTearDown(h.close);
    await h.play();
    await h.settle();
    final id = h.tracks.first;
    await h.c.setSongSpeed(id, on: true);
    await h.settle();
    expect(store.writes, [(id, 1)]);
    await h.c.setSpeed(1.5);
    await h.c.setSongSpeed(id, on: false);
    await h.c.pause(immediate: true);
    await h.settle();
    expect(h.engine.commands, contains('pause'));
    var finished = false;
    final flush = h.c.flushPlayback().then((_) => finished = true);
    await pumpEventQueue();
    expect(finished, isFalse);
    expect(store.writes, [(id, 1)]);
    store.gate!.complete();
    await flush;
    expect(finished, isTrue);
    expect(store.writes, [(id, 1), (id, null)]);
    expect(store.rows, isEmpty);
  });

  test('held keys coalesce per song behind one in-flight write', () async {
    final store = _Store()..gate = Completer<void>();
    final h = await Harness.create(songSpeeds: store);
    addTearDown(h.close);
    await h.play();
    await h.settle();
    final a = h.tracks.first;
    final b = h.tracks[1];
    await h.c.setSongSpeed(a, on: true);
    await h.settle();
    await Future.wait([for (var i = 0; i < 7; i++) h.c.changeSpeedBy(1)]);
    expect(h.engine.heardSpeed, 1.35);
    await h.c.next();
    await h.settle();
    await h.c.setSongSpeed(b, on: true);
    await h.c.setSpeed(0.75);
    expect(store.writes, [(a, 1)]);
    store.gate!.complete();
    await h.c.flushPlayback(listens: false);
    expect(store.writes, [(a, 1), (a, 1.35), (b, 0.75)]);
    expect(store.rows, {a: 1.35, b: 0.75});
  });

  test(
    'failed read and writes log, playback and later writes continue',
    () async {
      final logs = <LogRecord>[];
      final sub = Logger.root.onRecord.listen(logs.add);
      addTearDown(sub.cancel);
      final store = _Store()..fail = true;
      final h = await Harness.create(songSpeeds: store);
      addTearDown(h.close);
      await h.play();
      await h.settle();
      final id = h.tracks.first;
      expect(h.engine.heardSpeed, 1);
      await h.c.setSongSpeed(id, on: true);
      await h.c.setSpeed(1.5);
      await h.c.flushPlayback();
      expect(store.rows, isEmpty);
      expect(h.engine.heardSpeed, 1.5);
      expect(h.c.intent, PlayIntent.playing);
      expect(
        logs.any((l) => l.message.contains('song speeds not loaded')),
        isTrue,
      );
      expect(
        logs.any((l) => l.message.contains('song speed not saved')),
        isTrue,
      );
      store.fail = false;
      await h.c.changeSpeedBy(1);
      await h.c.flushPlayback();
      expect(store.rows, {id: 1.55});
      await h.c.next();
      await h.settle();
      expect(h.engine.heardSpeed, 1);
    },
  );
}
