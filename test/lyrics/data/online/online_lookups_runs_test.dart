import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/domain/online/playing_run.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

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
      expect(
        r.ownRuns.of(key),
        PlayingRun(failure: failure, failureOn: ownSource()),
      );
      expect(
        r.runsNow[key],
        PlayingRun(failure: failure, failureOn: ownSource()),
      );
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
      PlayingRun(
        running: true,
        failure: PlayingRunFailure.network,
        failureOn: ownSource(),
      ),
    );
    gate.complete(lyricsAnswer(synced: inlineLyrics));
    await r.settle();
    expect(r.ownRuns.of(key), isNull);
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
    r.runner.answer('a', 'lyrics.search', searchAnswer([]));
    r.lookups.watch(songTarget());
    await r.settle();
    expect(r.ownRuns.all, isEmpty);
  });

  for (final (name, leave) in <(String, void Function(LookupRig))>[
    ('disposed', (r) => r.lookups.dispose()),
    ('reset', (r) => r.lookups.reset()),
  ]) {
    test(
      '$name from the change callback of the run: not running after',
      () async {
        r.sourceLyrics.answerLyrics('own', inlineLyrics);
        var fired = false;
        r.runsHook = (m) {
          if (m[key]?.running == true && !fired) {
            fired = true;
            leave(r);
          }
        };
        r.lookups.watch(target);
        await r.settle();
        expect(fired, isTrue);
        if (name == 'disposed') expect(r.ownRuns.isRunning(key), isFalse);
        r.runsHook = null;
        await r.settle();
        expect(r.ownRuns.isRunning(key), isFalse);
      },
    );
  }

  test('a tapped run that failed: the wait follows its reason', () async {
    r.sources = [ownSource()];
    final tap = r.ownRuns.begin(key);
    r.lookups.watch(target);
    await r.settle();
    r.ownRuns.failed(tap, PlayingRunFailure.noAnswer, ownSource());
    await r.settle();
    expect(r.sourceLyrics.calls, isEmpty);
    final end = r.outcomes[target.jobKey];
    expect(end, isA<LookupFailed>());
    expect((end! as LookupFailed).reason, LookupFailReason.noAnswer);
  });
}
