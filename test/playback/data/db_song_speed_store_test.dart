import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/app_database.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/playback/data/db_song_speed_store.dart';
import 'package:kanaru/src/playback/domain/playback_speed.dart';
import 'package:kanaru/src/playback/domain/song_speed_store.dart';
import 'package:logging/logging.dart';

import '../../database/support/test_db.dart';

void main() {
  late AppDatabase db;
  late DbSongSpeedStore store;
  late TrackId track;
  late int source;
  var clockMs = 1000;

  setUp(() async {
    clockMs = 1000;
    db = openTestDb();
    store = DbSongSpeedStore(
      db,
      now: () => DateTime.fromMillisecondsSinceEpoch(clockMs),
    );
    source = await addSource(db);
    track = TrackId(await addTrack(db, source, locator: 'a.flac'));
  });
  tearDown(() => db.close());

  Future<List<Map<String, Object?>>> rows() async =>
      (await db
              .customSelect('SELECT * FROM song_speeds ORDER BY track_id')
              .get())
          .map((r) => r.data)
          .toList();

  test('loadAll is empty without rows', () async {
    expect(await store.loadAll(), isEmpty);
  });

  test('every grid step round-trips exactly', () async {
    for (var n = PlaybackSpeed.minSteps; n <= PlaybackSpeed.maxSteps; n++) {
      final want = PlaybackSpeed.fromSteps(n);
      expect(await store.set(track, want), isTrue, reason: '$n');
      expect((await store.loadAll())[track], want, reason: '$n');
    }
  });

  test('a value off the grid is snapped', () async {
    await store.set(track, 1.13);
    expect((await store.loadAll())[track], PlaybackSpeed.fromSteps(23));
    expect((await rows()).single['speed_pct'], 115);
  });

  test('a value outside the range is clamped', () async {
    await store.set(track, 0.1);
    expect((await store.loadAll())[track], PlaybackSpeed.min);
    await store.set(track, 9);
    expect((await store.loadAll())[track], PlaybackSpeed.max);
  });

  test('finite extremes are clamped before scaling and stored', () async {
    expect(await store.set(track, double.maxFinite), isTrue);
    expect((await store.loadAll())[track], PlaybackSpeed.max);
    expect((await rows()).single['speed_pct'], 200);
    expect(await store.set(track, -double.maxFinite), isTrue);
    expect((await store.loadAll())[track], PlaybackSpeed.min);
    expect((await rows()).single['speed_pct'], 50);
  });

  test('a value that is not finite is refused and changes nothing', () async {
    await store.set(track, 1.5);
    for (final v in [double.nan, double.infinity, double.negativeInfinity]) {
      expect(await store.set(track, v), isFalse);
    }
    expect((await store.loadAll())[track], 1.5);
    final other = TrackId(await addTrack(db, source, locator: 'b.flac'));
    expect(await store.set(other, double.nan), isFalse);
    expect((await store.loadAll()).containsKey(other), isFalse);
  });

  test('1.0 is an own speed and is stored', () async {
    expect(await store.set(track, 1), isTrue);
    expect(await store.loadAll(), {track: 1.0});
  });

  test('overwriting replaces the speed and moves updated_at', () async {
    await store.set(track, 1.25);
    clockMs = 5000;
    await store.set(track, 0.75);
    final r = await rows();
    expect(r, hasLength(1));
    expect(r.single['speed_pct'], 75);
    expect(r.single['updated_at'], 5000);
  });

  test('an unknown track is refused and leaves no row', () async {
    expect(await store.set(const TrackId(99999), 1.5), isFalse);
    expect(await rows(), isEmpty);
  });

  test('clear removes the row; clearing nothing is true', () async {
    await store.set(track, 1.5);
    expect(await store.clear(track), isTrue);
    expect(await rows(), isEmpty);
    expect(await store.clear(track), isTrue);
  });

  test('a stored percent off the grid reads as the nearest step', () async {
    await db.customStatement(
      'INSERT INTO song_speeds (track_id, speed_pct, updated_at) VALUES (?, 53, 1)',
      [track.value],
    );
    expect((await store.loadAll())[track], PlaybackSpeed.fromSteps(11));
  });

  test('loadAll on a closed database throws', () async {
    await db.close();
    await expectLater(store.loadAll(), throwsA(anything));
  });

  test('writes on a closed database report false and do not throw', () async {
    await store.set(track, 1.5);
    await db.close();
    expect(await store.set(track, 1.25), isFalse);
    expect(await store.clear(track), isFalse);
  });

  test('writes fired without awaiting land in call order, even beside a '
      'transaction of another caller', () async {
    final dir = Directory.systemTemp.createTempSync('song_speed_order');
    final fileDb = AppDatabase.file(File('${dir.path}/t.db'));
    addTearDown(() async {
      await fileDb.close();
      dir.deleteSync(recursive: true);
    });
    final src = await addSource(fileDb);
    final id = TrackId(await addTrack(fileDb, src, locator: 'o.flac'));
    final fileStore = DbSongSpeedStore(fileDb);

    // The writes are issued outside the transaction's zone, while it is open.
    final started = Completer<void>();
    final release = Completer<void>();
    final other = fileDb.transaction(() async {
      await fileDb.customSelect('SELECT 1').get();
      started.complete();
      await release.future;
    });
    await started.future;
    final fired = [
      fileStore.set(id, 0.5),
      fileStore.set(id, 1.5),
      fileStore.clear(id),
      fileStore.set(id, 1.75),
      fileStore.set(id, 1.25),
    ];
    release.complete();
    await other;
    expect(await Future.wait(fired), everyElement(isTrue));
    expect((await fileStore.loadAll())[id], 1.25);
  });

  test('a failed write logs the error type and no id', () async {
    final records = <LogRecord>[];
    final level = Logger.root.level;
    Logger.root.level = Level.ALL;
    final sub = Logger.root.onRecord.listen(records.add);
    addTearDown(() async {
      await sub.cancel();
      Logger.root.level = level;
    });
    const id = TrackId(987654);
    expect(await store.set(id, 1.5), isFalse);
    final mine = records.where((r) => r.loggerName == 'song_speed').toList();
    expect(mine, isNotEmpty);
    for (final r in mine) {
      expect(r.message, isNot(contains('987654')));
    }
  });

  group('NoSongSpeedStore', () {
    test('reads empty and keeps nothing', () async {
      const none = NoSongSpeedStore();
      expect(await none.loadAll(), isEmpty);
      expect(await none.set(track, 1.5), isFalse);
      expect(await none.clear(track), isFalse);
    });
  });
}
