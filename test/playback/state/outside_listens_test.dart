import 'dart:io';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/data/json_settings_store.dart';
import 'package:hilody/src/platform/domain/setting.dart';
import 'package:hilody/src/platform/state/device_id_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/data/play_log_writer.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/outside_listens.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/state/listen_recorder.dart';
import 'package:hilody/src/playback/state/listen_recorder_provider.dart';

import '../../database/support/test_db.dart';
import '../../support/async_settle.dart';

void main() {
  const day = Duration(days: 1);
  const enough = Duration(seconds: 60);
  late var db = openTestDb();
  late JsonSettingsStore store;
  late Directory dir;
  late ProviderContainer container;
  late int track;

  ProviderContainer open() => ProviderContainer(
    overrides: [
      appDatabaseProvider.overrideWithValue(db),
      settingsStoreProvider.overrideWithValue(store),
      deviceIdProvider.overrideWithValue('dev-1'),
    ],
  );

  Future<JsonSettingsStore> openStore() =>
      JsonSettingsStore.open(File('${dir.path}/settings.json'));

  setUp(() async {
    db = openTestDb();
    dir = Directory.systemTemp.createTempSync('outside_listens');
    store = await openStore();
    final source = await addSource(db);
    track = await addTrack(db, source, locator: 'a.mp3');
    await db.customUpdate(
      'UPDATE tracks SET duration_ms = 100000 WHERE id = ?',
      variables: [Variable.withInt(track)],
    );
    container = open();
  });
  tearDown(() async {
    container.dispose();
    await db.close();
    dir.deleteSync(recursive: true);
  });

  OutsideListens listens() => container.read(outsideListensProvider);
  ListenRecorder recorder() => container.read(listenRecorderProvider);

  Future<bool> record(DateTime startedAt, {Duration listened = enough}) =>
      listens().record(
        trackId: track,
        startedAt: startedAt,
        listened: listened,
      );

  Future<List<Map<String, Object?>>> rows() async => [
    for (final r
        in await db.customSelect('SELECT * FROM play_log ORDER BY id').get())
      r.data,
  ];

  DateTime ago(Duration d) => DateTime.now().subtract(d);

  test('writes the listen with the start time it was given', () async {
    final startedAt = ago(day * 3);
    expect(await record(startedAt), isTrue);
    final row = (await rows()).single;
    expect(row['track_id'], track);
    expect(row['played_at'], startedAt.millisecondsSinceEpoch);
    expect(row['listened_ms'], enough.inMilliseconds);
    expect(row['device_id'], 'dev-1');
  });

  test('refused: history off, rule not met, unknown track, bad time', () async {
    await writeSetting(store, historyEnabledSetting, false);
    expect(await record(ago(day)), isFalse);
    await writeSetting(store, historyEnabledSetting, true);
    // Half of 100 s is the rule.
    expect(
      await record(ago(day), listened: const Duration(seconds: 49)),
      isFalse,
    );
    expect(
      await listens().record(
        trackId: track + 1,
        startedAt: ago(day),
        // Enough for a track of unknown length.
        listened: const Duration(minutes: 5),
      ),
      isFalse,
    );
    expect(await record(ago(day * 8)), isFalse);
    expect(await record(ago(-day)), isFalse);
    expect(await rows(), isEmpty);
  });

  test('two listens at once are both written', () async {
    expect(await Future.wait([record(ago(day)), record(ago(day))]), [
      true,
      true,
    ]);
    expect(await rows(), hasLength(2));
  });

  test(
    'a cleared range refuses earlier listens, also after a restart',
    () async {
      final before = ago(const Duration(minutes: 1));
      expect(await record(before), isTrue);
      // No upper bound, and a day that ends later than now: neither may cover
      // what is played after the clear.
      expect(await recorder().clearHistory(), 1);
      await recorder().clearHistory(
        from: ago(day).millisecondsSinceEpoch,
        to: DateTime.now().add(day).millisecondsSinceEpoch,
      );
      expect(await record(before), isFalse);

      container.dispose();
      store = await openStore();
      container = open();
      expect(await record(before), isFalse);
      expect(await rows(), isEmpty);
      // The clear covers its own millisecond.
      final cleared = DateTime.now();
      await until(() => DateTime.now().difference(cleared).inMilliseconds > 1);
      expect(await record(DateTime.now()), isTrue);
    },
  );

  test('a listen after the close is an error, not a refusal', () async {
    await recorder().close();
    await expectLater(record(ago(day)), throwsStateError);
  });

  test('a listen outside the cleared range is still written', () async {
    await recorder().clearHistory(
      from: ago(day * 2).millisecondsSinceEpoch,
      to: ago(day).millisecondsSinceEpoch,
    );
    expect(await record(ago(day + const Duration(hours: 1))), isFalse);
    expect(await record(ago(day * 3)), isTrue);
    expect(await record(ago(const Duration(hours: 1))), isTrue);
  });

  test('a clear asked first is applied first', () async {
    final clear = recorder().clearHistory();
    final late = record(ago(day));
    await clear;
    expect(await late, isFalse);
  });

  test('ranges are dropped after seven days', () async {
    var now = day.inMilliseconds * 100;
    final rec = ListenRecorder(
      writer: PlayLogWriter(db),
      deviceId: () => 'dev-1',
      wallClock: () => now,
      clearedRanges: () => readSetting(store, clearedRangesSetting),
      saveClearedRanges: (r) => writeSetting(store, clearedRangesSetting, r),
    );
    await rec.clearHistory(from: 1, to: 2);
    now += (day * 8).inMilliseconds;
    await rec.clearHistory(from: 3, to: 4);
    expect(readSetting(store, clearedRangesSetting), [
      (from: 3, to: 4, at: now),
    ]);
    await rec.close();
  });

  test('the listen of the player keeps its count', () async {
    var pos = 0;
    final rec = recorder();
    ListenObservation at(int pos) => ListenObservation(
      token: const EngineToken(entryId: 1, generation: 1, handoff: 1),
      trackId: TrackId(track),
      context: null,
      position: Duration(seconds: pos),
      length: const Duration(seconds: 100),
      playing: true,
      speed: 1,
    );
    // Each step runs ahead of the clock by no more than the seek slack.
    for (; pos <= 30; pos++) {
      rec.observe(at(pos));
    }
    expect(await record(ago(day)), isTrue);
    for (; pos <= 55; pos++) {
      rec.observe(at(pos));
    }
    await rec.flush();
    final written = await rows();
    expect(written, hasLength(2));
    expect(written.first['listened_ms'], enough.inMilliseconds);
    expect(written.last['listened_ms'], 55000);
  });
}
