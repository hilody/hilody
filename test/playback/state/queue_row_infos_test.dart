import 'dart:async';

import 'package:drift/drift.dart' show TableUpdate;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/app_database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/state/queue_row_infos.dart';
import 'package:logging/logging.dart';

TrackInfo _info(TrackId id, String title) => TrackInfo(
  id: id,
  title: title,
  status: TrackAvailability.present,
  relPath: '${id.value}.mp3',
);

void main() {
  late AppDatabase db;

  setUp(() {
    db = AppDatabase(NativeDatabase.memory());
  });

  tearDown(() async {
    await db.close();
  });

  Future<void> touchTracks() async {
    db.notifyUpdates({const TableUpdate('tracks')});
    await pumpEventQueue();
  }

  test('every tracks change reaches a listener with a new value', () async {
    final container = ProviderContainer(
      overrides: [appDatabaseProvider.overrideWithValue(db)],
    );
    addTearDown(container.dispose);
    final seen = <int>[];
    container.listen(queueTracksChangedProvider, (_, next) {
      final v = next.value;
      if (v != null) seen.add(v);
    });
    await pumpEventQueue();
    await touchTracks();
    await touchTracks();
    await touchTracks();
    expect(seen, [1, 2, 3]);
  });

  testWidgets('queue row infos reload after each tracks change', (
    tester,
  ) async {
    var calls = 0;
    var title = 'a';
    final c = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(db),
        queueRowInfoLoaderProvider.overrideWithValue((ids) async {
          calls++;
          return [
            for (final id in ids)
              TrackInfo(
                id: id,
                title: title,
                status: TrackAvailability.present,
                relPath: 'x.mp3',
              ),
          ];
        }),
      ],
    );
    addTearDown(c.dispose);
    c.listen(queueRowInfosProvider, (_, _) {});
    c.read(queueRowInfosProvider.notifier).ensure(const [TrackId(1)]);
    await tester.pump();
    expect(c.read(queueRowInfosProvider)[const TrackId(1)]?.title, 'a');

    for (final next in ['b', 'c']) {
      title = next;
      db.notifyUpdates({const TableUpdate('tracks')});
      await tester.pump();
      await tester.pump(
        queueRowInfoReloadDelay + const Duration(milliseconds: 1),
      );
      await tester.pump();
      expect(c.read(queueRowInfosProvider)[const TrackId(1)]?.title, next);
    }
    expect(calls, 3);
  });

  testWidgets('changes that keep coming do not hold the reload back', (
    tester,
  ) async {
    final changes = StreamController<int>();
    addTearDown(changes.close);
    var title = 'a';
    final c = ProviderContainer(
      overrides: [
        queueTracksChangedProvider.overrideWith((_) => changes.stream),
        queueRowInfoLoaderProvider.overrideWithValue(
          (ids) async => [for (final id in ids) _info(id, title)],
        ),
      ],
    );
    addTearDown(c.dispose);
    c.listen(queueRowInfosProvider, (_, _) {});
    c.read(queueRowInfosProvider.notifier).ensure(const [TrackId(1)]);
    await tester.pump();
    title = 'b';
    // A scan: a change every half delay, for three delays.
    for (var i = 1; i <= 6; i++) {
      changes.add(i);
      await tester.pump(queueRowInfoReloadDelay ~/ 2);
    }
    expect(c.read(queueRowInfosProvider)[const TrackId(1)]?.title, 'b');
    await tester.pump(queueRowInfoReloadDelay);
  });

  testWidgets(
    'stale reload keeps the new window cached and schedules its reload',
    (tester) async {
      final changes = StreamController<int>();
      addTearDown(changes.close);
      final requested = <List<TrackId>>[];
      final pending = <Completer<List<TrackInfo>>>[];
      final c = ProviderContainer(
        overrides: [
          queueTracksChangedProvider.overrideWith((_) => changes.stream),
          queueRowInfoLoaderProvider.overrideWithValue((ids) {
            requested.add(List.of(ids));
            final completer = Completer<List<TrackInfo>>();
            pending.add(completer);
            return completer.future;
          }),
        ],
      );
      addTearDown(c.dispose);
      c.listen(queueRowInfosProvider, (_, _) {});
      final notifier = c.read(queueRowInfosProvider.notifier);

      const a = TrackId(1);
      const b = TrackId(2);

      // Load B into cache, then move the window to A and load A.
      notifier.ensure(const [b]);
      pending.removeAt(0).complete([_info(b, 'B1')]);
      await tester.pump();

      notifier.ensure(const [a]);
      pending.removeAt(0).complete([_info(a, 'A1')]);
      await tester.pump();
      expect(c.read(queueRowInfosProvider)[a]?.title, 'A1');
      expect(c.read(queueRowInfosProvider)[b]?.title, 'B1');

      // Tracks change starts a debounced reload of A.
      changes.add(1);
      await tester.pump();
      await tester.pump(queueRowInfoReloadDelay);
      expect(requested.last, const [a]);
      expect(pending, hasLength(1));

      // Scroll to B (already cached) while A's reload is in flight.
      notifier.ensure(const [b]);
      expect(pending, hasLength(1));

      // Releasing A's stale reload must keep B and schedule B's reload.
      pending.removeAt(0).complete([_info(a, 'A2')]);
      await tester.pump();
      expect(c.read(queueRowInfosProvider)[b]?.title, 'B1');

      await tester.pump(queueRowInfoReloadDelay);
      expect(requested.last, const [b]);
      expect(pending, hasLength(1));

      // Calling ensure again with an equal window list does not re-debounce.
      notifier.ensure([const TrackId(2)]);
      pending.removeAt(0).complete([_info(b, 'B2')]);
      await tester.pump();
      expect(c.read(queueRowInfosProvider)[b]?.title, 'B2');

      await tester.pump(queueRowInfoReloadDelay * 2);
      expect(pending, isEmpty);
      expect(requested, hasLength(4));
    },
  );

  testWidgets('disposing during a stale reload schedules nothing', (
    tester,
  ) async {
    final changes = StreamController<int>();
    addTearDown(changes.close);
    final requested = <List<TrackId>>[];
    final pending = <Completer<List<TrackInfo>>>[];
    final c = ProviderContainer(
      overrides: [
        queueTracksChangedProvider.overrideWith((_) => changes.stream),
        queueRowInfoLoaderProvider.overrideWithValue((ids) {
          requested.add(List.of(ids));
          final completer = Completer<List<TrackInfo>>();
          pending.add(completer);
          return completer.future;
        }),
      ],
    );
    c.listen(queueRowInfosProvider, (_, _) {});
    final notifier = c.read(queueRowInfosProvider.notifier);

    const a = TrackId(1);
    const b = TrackId(2);
    notifier.ensure(const [a]);
    pending.removeAt(0).complete([_info(a, 'A1')]);
    await tester.pump();

    changes.add(1);
    await tester.pump();
    await tester.pump(queueRowInfoReloadDelay);
    notifier.ensure(const [b]);
    c.dispose();

    // A reload armed after dispose would read the disposed state and log a
    // warning; nothing may be logged.
    final records = <LogRecord>[];
    final sub = Logger('QueueRowInfos').onRecord.listen(records.add);
    addTearDown(sub.cancel);
    pending.removeAt(0).complete([_info(a, 'A2')]);
    await tester.pump(queueRowInfoReloadDelay * 2);
    expect(records, isEmpty);
    expect(requested, [
      const [a],
      const [a],
      const [b],
    ]);
  });

  testWidgets('a throwing loader logs a warning and keeps placeholders', (
    tester,
  ) async {
    final records = <LogRecord>[];
    final sub = Logger('QueueRowInfos').onRecord.listen(records.add);
    addTearDown(sub.cancel);

    final changes = StreamController<int>();
    addTearDown(changes.close);
    var shouldThrow = true;
    final c = ProviderContainer(
      overrides: [
        queueTracksChangedProvider.overrideWith((_) => changes.stream),
        queueRowInfoLoaderProvider.overrideWithValue((ids) async {
          if (shouldThrow) throw StateError('secret path');
          return [for (final id in ids) _info(id, 'ok')];
        }),
      ],
    );
    addTearDown(c.dispose);
    c.listen(queueRowInfosProvider, (_, _) {});
    final notifier = c.read(queueRowInfosProvider.notifier);

    // Initial load throws: warning logged, placeholder kept.
    notifier.ensure(const [TrackId(1)]);
    await tester.pump();
    expect(c.read(queueRowInfosProvider), isEmpty);
    expect(records, hasLength(1));
    expect(records.single.level, Level.WARNING);
    expect(records.single.message, contains('StateError'));
    expect(records.single.message, isNot(contains('secret path')));

    // Succeed once, then make reload throw: warning logged, state kept.
    records.clear();
    shouldThrow = false;
    notifier.ensure(const [TrackId(1)]);
    await tester.pump();
    expect(c.read(queueRowInfosProvider)[const TrackId(1)]?.title, 'ok');

    shouldThrow = true;
    changes.add(1);
    await tester.pump();
    await tester.pump(queueRowInfoReloadDelay);
    await tester.pump();
    expect(c.read(queueRowInfosProvider)[const TrackId(1)]?.title, 'ok');
    expect(records, hasLength(1));
    expect(records.single.level, Level.WARNING);
    expect(records.single.message, contains('StateError'));
    expect(records.single.message, isNot(contains('secret path')));
  });
}
