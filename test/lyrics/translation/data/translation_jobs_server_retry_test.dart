import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/translation/translation_cache_store.dart';
import 'package:hilody/src/lyrics/data/translation/translation_job_types.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_failure.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../../support/async_settle.dart';
import '../support/translation_test_support.dart';

const _a = 'plugin-a';
const _serverError = RunScriptError(RunErrorKind.server, 'x');
const _serverFailed = JobFailed(TranslationFailure.server(), version: 1);

/// The automatic resends of a chunk the service answered with a server
/// error.
void main() {
  const lines = ['a', 'b'];
  final key = keyOf(hashOf(lines));
  final view = Object();
  late EngineRig rig;

  EngineRig rigOf({
    Duration? delay = const Duration(milliseconds: 1),
    int parallel = 1,
    int maxLines = 50,
    int resends = 1,
  }) {
    final r = EngineRig(
      serverRetryDelays: [if (delay != null) ...List.filled(resends, delay)],
      parallel: parallel,
    );
    r.services.plugins[_a] = snapshotOf(_a, maxLines: maxLines);
    addTearDown(r.dispose);
    return rig = r;
  }

  /// Answers the runs in order; past the end of [fail] they translate.
  void script(List<RunOutcome?> fail) {
    var run = 0;
    rig.runner.on(_a, 'translate.lines', (request, _) {
      final i = run++;
      return (i < fail.length ? fail[i] : null) ?? translated(request);
    });
  }

  List<List<String>> sent() => rig.runner.calls.map(sentLines).toList();

  Future<void> finish([List<String> of = lines]) async {
    rig.jobs.request(key, JobRequest(lines: of), view);
    await rig.jobs.whenIdle();
  }

  test('a server error then an answer: sent once more, no failure', () async {
    rigOf();
    script([_serverError]);
    await finish();
    expect(sent(), [lines, lines]);
    expect(rig.jobs.statuses, isEmpty);
    expect(rig.seen.expand((s) => s.values).whereType<JobFailed>(), isEmpty);
  });

  test('two server errors: the failure, after exactly two sends', () async {
    rigOf();
    script([_serverError, _serverError]);
    await finish();
    expect(sent(), [lines, lines]);
    expect(rig.jobs.statuses[key], _serverFailed);
  });

  for (final (errors, failed) in [(2, false), (3, true)]) {
    test('two waits, $errors server errors: three sends', () async {
      rigOf(resends: 2);
      script(List.filled(errors, _serverError));
      await finish();
      expect(sent(), [lines, lines, lines]);
      expect(rig.jobs.statuses[key], failed ? _serverFailed : isNull);
    });
  }

  test('one of two chunks fails: only that one is sent again', () async {
    rigOf(parallel: 2, maxLines: 1);
    script([_serverError]);
    await finish();
    expect(sent(), [
      ['a'],
      ['b'],
      ['a'],
    ]);
    expect(rig.jobs.statuses, isEmpty);
  });

  test('the chunk that came back shows while the other one waits', () async {
    rigOf(parallel: 2, maxLines: 1, delay: const Duration(milliseconds: 200));
    script([_serverError]);
    rig.jobs.request(key, const JobRequest(lines: lines), view);
    await until(() {
      final status = rig.jobs.statuses[key];
      return status is JobRunning && status.linesDone == 1;
    });
    expect(rig.runner.calls, hasLength(2), reason: 'not sent again yet');
    await rig.jobs.whenIdle();
  });

  /// Two chunks in flight at once, answered by hand.
  HandRuns handRig({Duration delay = const Duration(milliseconds: 1)}) {
    rigOf(delay: delay, parallel: 2, maxLines: 1);
    final hand = HandRuns();
    rig.runner.on(_a, 'translate.lines', hand.call);
    rig.jobs.request(key, const JobRequest(lines: lines), view);
    return hand;
  }

  Future<void> answerRest(HandRuns hand) async {
    await until(() => hand.running.isNotEmpty);
    while (hand.running.isNotEmpty) {
      hand.answer(translated);
      await pumpEventQueue();
    }
    await rig.jobs.whenIdle();
  }

  test('sent again while the other chunk is still in flight', () async {
    final hand = handRig();
    await until(() => hand.running.length == 2);
    hand.answer((_) => _serverError);
    await until(() => rig.runner.calls.length == 3);
    expect(hand.running.map(sentLines), [
      ['b'],
      ['a'],
    ]);
    await answerRest(hand);
    expect(rig.jobs.statuses, isEmpty);
  });

  test("the other chunk's error cuts the wait short", () async {
    final hand = handRig(delay: const Duration(hours: 1));
    await until(() => hand.running.length == 2);
    hand.answer((_) => _serverError);
    await pumpEventQueue();
    hand.answer((_) => const RunScriptError(RunErrorKind.auth, 'x'));
    await rig.jobs.whenIdle();
    expect(rig.runner.calls, hasLength(2));
    expect(
      rig.jobs.statuses[key],
      const JobFailed(TranslationFailure.badKey(), version: 1),
    );
  });

  test('a resend queued at the gate is dropped by that error', () async {
    final hand = handRig();
    await until(() => hand.running.length == 2);
    // Another job queues for the slot the failed chunk frees.
    final other = keyOf(hashOf(['z']));
    rig.jobs.request(other, const JobRequest(lines: ['z']), view);
    await pumpEventQueue();
    hand.answer((_) => _serverError);
    await until(() => rig.runner.calls.length == 3);
    // reuse-ok: test-real-sleep: negative-past-interval: the 1 ms resend wait ends and it queues at the gate, which has no hook
    await Future<void>.delayed(const Duration(milliseconds: 30));
    hand.answer((_) => const RunScriptError(RunErrorKind.auth, 'x'));
    await answerRest(hand);
    expect(sent(), [
      ['a'],
      ['b'],
      ['z'],
    ]);
  });

  test('closed, then shown again in the same round: the run goes on', () async {
    final hand = handRig(delay: const Duration(milliseconds: 100));
    await until(() => hand.running.length == 2);
    hand.answer((_) => _serverError);
    await pumpEventQueue();
    rig.jobs.release(key, view);
    // reuse-ok: test-real-sleep: negative-past-interval: outlasts the 100 ms resend wait so the closed job drops the resend
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(rig.runner.calls, hasLength(2));
    rig.jobs.request(key, const JobRequest(lines: lines), view);
    hand.answer((_) => const RunBusy());
    await answerRest(hand);
    expect(rig.jobs.statuses, isEmpty);
    expect((await rig.store.lookup(_cacheKey(key)))!.complete, isTrue);
  });

  test('a dropped chunk beside a resend that found no slot: the run goes '
      'on', () async {
    rigOf(parallel: 2, maxLines: 1);
    final hand = HandRuns();
    rig.runner.on(_a, 'translate.lines', hand.call);
    final other = keyOf(hashOf(['z']));
    rig.jobs.request(other, const JobRequest(lines: ['z']), view);
    await until(() => hand.running.length == 1);
    rig.jobs.request(key, const JobRequest(lines: lines), view);
    await until(() => hand.running.length == 2);
    // "b" waits behind "z" and is dropped when its turn comes.
    rig.on = false;
    hand.answer(translated);
    await pumpEventQueue();
    rig.on = true;
    hand.answer((_) => _serverError);
    await until(() => hand.running.isNotEmpty);
    hand.answer((_) => const RunBusy());
    await answerRest(hand);
    expect(rig.jobs.statuses, isEmpty);
    expect((await rig.store.lookup(_cacheKey(key)))!.complete, isTrue);
  });

  test(
    'settings saved while waiting: the row still reads as differing',
    () async {
      final hand = handRig(delay: const Duration(milliseconds: 50));
      await until(() => hand.running.length == 2);
      hand.answer((_) => _serverError);
      await pumpEventQueue();
      rig.services.plugins[_a] = snapshotOf(
        _a,
        maxLines: 1,
        settings: '{"new":1}',
      );
      await until(() => hand.running.length == 2);
      // The one sent again comes back first.
      hand.answer(translated, at: 1);
      await pumpEventQueue();
      await answerRest(hand);
      final row = await rig.store.lookup(_cacheKey(key));
      expect(row!.settingsJson, snapshotOf(_a).settingsJson);
    },
  );

  test('each chunk of a pass has its own resend', () async {
    rigOf(maxLines: 1);
    script([_serverError, null, _serverError]);
    await finish();
    expect(sent(), [
      ['a'],
      ['a'],
      ['b'],
      ['b'],
    ]);
    expect(rig.jobs.statuses, isEmpty);
  });

  for (final (name, outcome, delay) in <(String, RunOutcome, Duration?)>[
    ('429', const RunScriptError(RunErrorKind.rateLimited, 'x'), Duration.zero),
    ('quota', const RunScriptError(RunErrorKind.quota, 'x'), Duration.zero),
    ('network', const RunFailed(RunFailReason.timeout), Duration.zero),
    ('no delay (translation)', _serverError, null),
  ]) {
    test('$name: one send, failed at once', () async {
      rigOf(delay: delay);
      script([outcome]);
      await finish();
      expect(sent(), [lines]);
      expect(rig.jobs.statuses[key], isA<JobFailed>());
    });
  }

  test("the other chunk's error the user must act on does not wait", () async {
    rigOf(delay: const Duration(hours: 1), parallel: 2, maxLines: 1);
    script([_serverError, const RunScriptError(RunErrorKind.auth, 'x')]);
    await finish();
    expect(rig.runner.calls, hasLength(2));
    expect(
      rig.jobs.statuses[key],
      const JobFailed(TranslationFailure.badKey(), version: 1),
    );
  });

  test('while waiting: still running, and the gate is free', () async {
    rigOf(delay: const Duration(milliseconds: 100));
    script([_serverError]);
    rig.jobs.request(key, const JobRequest(lines: lines), view);
    await until(() => rig.runner.calls.length == 1);
    final other = keyOf(hashOf(['z']));
    rig.jobs.request(other, const JobRequest(lines: ['z']), view);
    await until(() => rig.runner.calls.length == 2);
    expect(sent().last, ['z']);
    expect(rig.jobs.statuses[key], isA<JobRunning>());
    await rig.jobs.whenIdle();
    expect(sent().last, lines);
  });

  for (final (name, stop) in <(String, void Function())>[
    ('the last view leaves', () => rig.jobs.release(key, view)),
    ('the job may no longer send', () => rig.on = false),
    ('the engine is disposed', () => rig.jobs.dispose()),
  ]) {
    test('$name while waiting: nothing is sent again', () async {
      rigOf(delay: const Duration(milliseconds: 50));
      script([_serverError]);
      rig.jobs.request(key, const JobRequest(lines: lines), view);
      await until(() => rig.runner.calls.length == 1);
      await pumpEventQueue();
      stop();
      await rig.jobs.whenIdle();
      expect(sent(), [lines]);
      expect(rig.jobs.statuses, isEmpty);
    });
  }

  test('a re-run cancelled while waiting is not sent again', () async {
    rigOf(delay: const Duration(milliseconds: 50));
    script([_serverError]);
    rig.jobs.request(key, const JobRequest(lines: lines), view, forced: true);
    await until(() => rig.runner.calls.length == 1);
    await pumpEventQueue();
    rig.jobs.cancelForced(key);
    await rig.jobs.whenIdle();
    expect(sent(), [lines]);
    expect(rig.jobs.statuses, isEmpty);
  });

  test('an answer the store cannot keep is not sent again', () async {
    final r = EngineRig(
      cache: _NoWriteStore.new,
      serverRetryDelays: const [Duration.zero],
    );
    r.services.plugins[_a] = snapshotOf(_a);
    addTearDown(r.dispose);
    rig = r;
    script([]);
    await finish();
    expect(sent(), [lines]);
    expect(rig.jobs.statuses[key], _serverFailed);
  });
}

TranslationKey _cacheKey(JobKey key) =>
    JobState(key, const JobRequest(lines: [])).cacheKey;

class _NoWriteStore extends TranslationCacheStore {
  _NoWriteStore(super.db);

  @override
  Future<TranslationWrite> mergeChunk(
    TranslationKey key,
    Map<String, String> lines, {
    required String settingsJson,
    required int now,
  }) async => TranslationWrite.failed;
}
