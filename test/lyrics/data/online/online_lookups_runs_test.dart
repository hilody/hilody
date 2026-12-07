import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/tables.dart';
import 'package:kanaru/src/lyrics/domain/online/playing_run.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../../../database/support/test_db.dart';
import '../../support/fake_plugin_runner.dart';
import '../../support/online_lookup_rig.dart';

void main() {
  late LookupRig r;
  setUp(() async {
    r = LookupRig();
    await addTrack(r.db, await addSource(r.db), locator: 'a.flac');
    r.sources = [ownSource()];
  });
  tearDown(() => r.dispose());

  final target = songTarget(item: ownItem);
  final key = ownItem.cacheKey;

  test(
    'a run goes while the source is asked and ends with the answer',
    () async {
      final gate = r.sourceLyrics.block('own');
      r.lookups.watch(target);
      await r.settle();
      expect(r.ownRuns.isRunning(key), isTrue);
      gate.complete(lyricsAnswer(synced: inlineLyrics));
      await r.settle();
      expect(r.ownRuns.of(key), isNull);
    },
  );

  test('the row is written before the spinner ends', () async {
    // A read issued the moment the run ends comes after every write made
    // before it: it must already see the row.
    Future<List<OnlineLyricsRow>>? atEnd;
    r.runsHook = (m) {
      if (!m.containsKey(key) && atEnd == null) {
        atEnd = r.cache.readFresh(key, now: r.nowMs);
      }
    };
    r.sourceLyrics.answerLyrics('own', inlineLyrics);
    r.lookups.watch(target);
    await r.settle();
    expect(await atEnd, hasLength(1));
  });

  test('no lyrics: a miss row, no failure', () async {
    r.sourceLyrics.answerNone('own');
    r.lookups.watch(target);
    await r.settle();
    expect(r.ownRuns.of(key), isNull);
    expect(
      (await r.cache.readFresh(key, now: r.nowMs)).single.status,
      OnlineLyricsStatus.notFound,
    );
  });

  for (final (name, outcome, failure)
      in <(String, RunOutcome, PlayingRunFailure)>[
        (
          'a timeout',
          const RunFailed(RunFailReason.timeout),
          PlayingRunFailure.network,
        ),
        (
          'needs config',
          const RunNeedsConfig([]),
          PlayingRunFailure.needsConfig,
        ),
        ('busy', const RunBusy(), PlayingRunFailure.noAnswer),
      ]) {
    test('$name is recorded as a failure', () async {
      r.sourceLyrics.answer('own', outcome);
      r.lookups.watch(target);
      await r.settle();
      expect(r.ownRuns.of(key), PlayingRun(failure: failure));
      expect(r.runsNow[key], PlayingRun(failure: failure));
    });
  }

  test('a failure stays while the next run goes, an answer drops it', () async {
    r.sourceLyrics.answer('own', const RunFailed(RunFailReason.timeout));
    r.lookups.watch(target);
    await r.settle();
    final gate = r.sourceLyrics.block('own');
    r.clock = r.clock.add(const Duration(minutes: 5));
    await r.restartIfIdle(target);
    expect(
      r.ownRuns.of(key),
      const PlayingRun(running: true, failure: PlayingRunFailure.network),
    );
    gate.complete(lyricsAnswer(synced: inlineLyrics));
    await r.settle();
    expect(r.ownRuns.of(key), isNull);
  });

  test('reset forgets the failure', () async {
    r.sourceLyrics.answer('own', const RunFailed(RunFailReason.timeout));
    r.lookups.watch(target);
    await r.settle();
    r.sourceLyrics.block('own');
    r.lookups.retryAll();
    await r.settle();
    expect(r.ownRuns.of(key), const PlayingRun(running: true));
  });

  test('released during the run: not running afterwards', () async {
    r.sourceLyrics.block('own');
    final watch = r.lookups.watch(target);
    await r.settle();
    expect(r.ownRuns.isRunning(key), isTrue);
    watch.release();
    await r.settle();
    expect(r.ownRuns.isRunning(key), isFalse);
  });

  test('reset during the run: the old run ends, the new one goes', () async {
    r.sourceLyrics.block('own');
    r.lookups.watch(target);
    await r.settle();
    r.sourceLyrics.answerLyrics('own', inlineLyrics);
    r.lookups.reset();
    await r.settle();
    expect(r.ownRuns.isRunning(key), isFalse);
    expect(r.sourceLyrics.callsOf('own'), 2);
  });

  test('disposed during the run: not running afterwards', () async {
    r.sourceLyrics.block('own');
    r.lookups.watch(target);
    await r.settle();
    r.lookups.dispose();
    await r.settle();
    expect(r.ownRuns.isRunning(key), isFalse);
  });

  test('a database error during the walk: not running afterwards', () async {
    r.sourceLyrics.answerLyrics('own', inlineLyrics);
    await r.db.close();
    r.lookups.watch(target);
    await r.settle();
    expect(r.ownRuns.isRunning(key), isFalse);
  });

  test('a lyrics plugin run is no run of the own source', () async {
    r.sources = [fakeSource('a')];
    r.runner.answer('a', 'search', searchAnswer([]));
    r.lookups.watch(songTarget());
    await r.settle();
    expect(r.ownRuns.all, isEmpty);
  });
}
