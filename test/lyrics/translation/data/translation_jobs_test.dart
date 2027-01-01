import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/translation/romanize_script.dart';
import 'package:hilody/src/lyrics/data/translation/translate_runner.dart';
import 'package:hilody/src/lyrics/data/translation/translation_cache_store.dart';
import 'package:hilody/src/lyrics/data/translation/translation_job_types.dart';
import 'package:hilody/src/lyrics/domain/translation/translation_failure.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/domain/run/run_request.dart';
import 'package:hilody/src/lyrics/data/translation/translation_gate.dart';

import '../support/translation_test_support.dart';

const _a = 'plugin-a';
final _key = keyOf('h1');
const TranslationKey _cacheKey = (
  contentHash: 'h1',
  installId: _a,
  targetLang: 'vi',
);

JobRequest _req(List<String> lines) => JobRequest(lines: lines);

void main() {
  late EngineRig rig;
  final w1 = Object();
  final w2 = Object();

  EngineRig newRig({TranslationCacheStore Function(dynamic)? cache}) {
    final r = EngineRig(cache: cache == null ? null : (db) => cache(db));
    r.services.plugins[_a] = snapshotOf(_a, maxLines: 2);
    return r;
  }

  setUp(() => rig = newRig());
  tearDown(() => rig.dispose());

  Future<TranslationCacheRow?> row([TranslationKey? key]) =>
      rig.store.lookup(key ?? _cacheKey);

  test('a request for one install sends nothing to another under the same '
      'id', () async {
    final rig = EngineRig();
    addTearDown(rig.dispose);
    rig.services.plugins['plugin-a'] = snapshotOf('plugin-a');
    rig.jobs.request(
      keyOf('h'),
      const JobRequest(lines: ['one'], installedAt: 5),
      'view',
    );
    await rig.jobs.whenIdle();
    expect(rig.runner.calls, isEmpty);
    expect(rig.jobs.statuses, isEmpty);
  });

  group('a job', () {
    test(
      'sends the chunks one by one, caches each, then completes the row',
      () async {
        rig.runner.on(_a, 'translate.lines', (r, _) => translated(r));
        rig.jobs.request(_key, _req(['a', 'b', 'c', 'd', 'e']), w1);
        await rig.jobs.whenIdle();

        expect(rig.runner.calls.map(sentLines), [
          ['a', 'b'],
          ['c', 'd'],
          ['e'],
        ]);
        final saved = (await row())!;
        expect(saved.complete, isTrue);
        expect(saved.lines['e'], 'T:e');
        expect(saved.sourceLang, 'ja');
        expect(saved.settingsJson, '{"pluginVersion":1}');
        expect(rig.jobs.statuses, isEmpty);
        final running = [
          for (final s in rig.seen)
            if (s[_key] case final JobRunning r) (r.done, r.total),
        ];
        expect(running, [(0, 0), (0, 3), (1, 3), (2, 3)]);
      },
    );

    test('sends no configAppend and never logs the input', () async {
      rig.runner.on(_a, 'translate.lines', (r, _) => translated(r));
      rig.jobs.request(_key, _req(['a']), w1);
      await rig.jobs.whenIdle();
      for (final call in rig.runner.calls) {
        expect(call.configAppend, isEmpty);
        expect(call.logInput, isFalse);
      }
    });

    test('is joined, not run twice, when two views ask for it', () async {
      rig.runner.on(_a, 'translate.lines', (r, _) => translated(r));
      rig.jobs.request(_key, _req(['a']), w1);
      rig.jobs.request(_key, _req(['a']), w2);
      await rig.jobs.whenIdle();
      expect(rig.runner.calls, hasLength(1));
    });

    test('a complete row is not sent again', () async {
      rig.runner.on(_a, 'translate.lines', (r, _) => translated(r));
      rig.jobs.request(_key, _req(['a']), w1);
      await rig.jobs.whenIdle();
      rig.jobs.request(_key, _req(['a']), w1);
      await rig.jobs.whenIdle();
      expect(rig.runner.calls, hasLength(1));
    });

    test('over the caps nothing is sent: tooLong', () async {
      rig.services.plugins[_a] = snapshotOf(_a, maxLines: 1);
      rig.jobs.request(
        _key,
        _req([for (var i = 0; i < 21; i++) 'line $i']),
        w1,
      );
      await rig.jobs.whenIdle();
      expect(rig.runner.calls, isEmpty);
      expect(
        rig.jobs.statuses[_key],
        const JobFailed(TranslationFailure.tooLong(), version: 1),
      );
    });
  });

  group('two chunks at a time', () {
    late EngineRig two;
    late HandRuns hand;
    final lines = ['a', 'b', 'c', 'd', 'e', 'f'];
    setUp(() {
      two = EngineRig(parallel: 2);
      two.services.plugins[_a] = snapshotOf(_a, maxLines: 2);
      hand = HandRuns();
      two.runner.on(_a, 'translate.lines', hand.call);
    });
    tearDown(() => two.dispose());

    Future<void> answer(
      RunOutcome Function(PluginRunRequest) outcome, {
      int at = 0,
    }) async {
      hand.answer(outcome, at: at);
      await pumpEventQueue();
    }

    Future<void> start({bool forced = false}) async {
      two.jobs.request(_key, _req(lines), w1, forced: forced);
      await pumpEventQueue();
    }

    test('translation itself still sends one', () async {
      rig.runner.on(_a, 'translate.lines', hand.call);
      rig.jobs.request(_key, _req(lines), w1);
      await pumpEventQueue();
      expect(hand.running, hasLength(1));
    });

    for (final first in [0, 1]) {
      test('a plugin switch with two in flight, answer $first first: the kept '
          'chunk stays as the old version, the other goes again', () async {
        await start();
        two.services.plugins[_a] = snapshotOf(
          _a,
          version: 2,
          maxLines: 2,
          settings: '{"pluginVersion":2}',
        );
        RunOutcome switched(PluginRunRequest _) =>
            const RunCancelled(RunCancelReason.pluginChanged);
        await answer(first == 0 ? translated : switched);
        await answer(first == 0 ? switched : translated);
        expect(hand.running.map(sentLines), [
          if (first == 0) ['c', 'd'] else ['a', 'b'],
          ['e', 'f'],
        ]);
        await answer(translated);
        await answer(translated);
        await two.jobs.whenIdle();
        final saved = (await two.store.lookup(_cacheKey))!;
        expect(saved.lines.keys.toSet(), lines.toSet());
        expect(saved.complete, isTrue);
        expect(saved.settingsJson, '{"pluginVersion":1}');
      });
    }

    for (final (reason, sends) in [('switched', 6), ('busy', 4)]) {
      test('$reason counts once per round', () async {
        await start();
        final RunOutcome outcome = reason == 'busy'
            ? const RunBusy()
            : const RunCancelled(RunCancelReason.pluginChanged);
        while (hand.running.isNotEmpty) {
          await answer((_) => outcome);
        }
        await two.jobs.whenIdle();
        expect(two.runner.calls, hasLength(sends));
        expect(two.jobs.statuses[_key], isA<JobFailed>());
      });
    }

    test('both fail: the one the user must act on is reported', () async {
      final until = DateTime.utc(2026, 11, 24, 13);
      await start();
      await answer((_) => const RunOk('not json'));
      await answer((_) => RunPaused(until));
      await two.jobs.whenIdle();
      expect(
        two.jobs.statuses[_key],
        JobFailed(TranslationFailure.rateLimited(until), version: 1),
      );
    });

    test('one fails and one is cancelled: the failure is reported', () async {
      await start();
      await answer((_) => const RunCancelled(RunCancelReason.caller));
      await answer((_) => const RunOk('not json'));
      await two.jobs.whenIdle();
      expect(two.jobs.statuses[_key], isA<JobFailed>());
    });

    test('a cancelled forced run stops both and writes nothing', () async {
      await start(forced: true);
      two.jobs.cancelForced(_key);
      await answer(translated);
      await answer(translated);
      await two.jobs.whenIdle();
      expect(two.runner.calls, hasLength(2));
      expect(await two.store.lookup(_cacheKey), isNull);
      expect(two.jobs.statuses, isEmpty);
    });
  });

  group('the gate with two slots', () {
    test(
      'lets two through in order and gives a slot back on a throw',
      () async {
        final gate = TranslationGate(2);
        final started = <int>[];
        final done = [for (var i = 0; i < 4; i++) Completer<void>()];
        final runs = [
          for (var i = 0; i < 4; i++)
            gate.run(() => true, () {
              started.add(i);
              return done[i].future;
            }),
        ];
        final failed = expectLater(runs[1], throwsStateError);
        await pumpEventQueue();
        expect(started, [0, 1]);
        done[1].completeError(StateError('boom'));
        await failed;
        await pumpEventQueue();
        expect(started, [0, 1, 2]);
        done[0].complete();
        await pumpEventQueue();
        expect(started, [0, 1, 2, 3]);
        done[2].complete();
        done[3].complete();
        await Future.wait([runs[0], runs[2], runs[3]]);
        expect(gate.waiting, 0);
      },
    );

    test('gives the slot back on a throw with nobody waiting', () async {
      final gate = TranslationGate(1);
      await expectLater(
        gate.run(() => true, () async => throw StateError('boom')),
        throwsStateError,
      );
      var ran = false;
      unawaited(gate.run(() => true, () async => ran = true));
      await pumpEventQueue();
      expect(ran, isTrue);
    });
  });

  group('an unsupported target', () {
    test('fails before sending anything and caches nothing', () async {
      rig.runner.on(_a, 'translate.lines', (r, _) => translated(r));
      final ja = keyOf('h1', to: 'ja');
      rig.jobs.request(ja, _req(['a']), w1);
      await rig.jobs.whenIdle();
      expect(rig.runner.calls, isEmpty);
      expect(
        rig.jobs.statuses[ja],
        const JobFailed(
          TranslationFailure.unsupportedLanguage('ja'),
          version: 1,
        ),
      );
      expect(
        await row((contentHash: 'h1', installId: _a, targetLang: 'ja')),
        isNull,
      );
    });
  });

  test('disposing the engine cancels the forced run in flight', () async {
    rig.runner.blockUntilCancelled(_a, 'translate.lines');
    rig.jobs.request(_key, _req(['a']), w1, forced: true);
    await pumpEventQueue();
    rig.jobs.dispose();
    await pumpEventQueue();
    expect(rig.runner.cancelled, hasLength(1));
  });

  group('failed jobs nobody watches', () {
    for (final (name, script, to) in [
      ('translate.lines', const TranslateScript() as ChunkScript, 'vi'),
      ('romanize.lines', const RomanizeScript(), 'ja'),
    ]) {
      group(name, () {
        late EngineRig r;
        setUp(() {
          r = EngineRig(script: script);
          r.services.plugins[_a] = snapshotOf(_a, languages: [to]);
          r.runner.answer(_a, name, const RunFailed(RunFailReason.timeout));
        });
        tearDown(() => r.dispose());

        JobKey song(int i) => keyOf('s$i', to: to);

        /// Fails song [i] while [w1] watches it, then lets go unless [keep].
        Future<void> fail(int i, {bool keep = false}) async {
          r.jobs.request(song(i), _req(['old$i']), w1);
          await r.jobs.whenIdle();
          if (!keep) r.jobs.release(song(i), w1);
        }

        Future<List<String>> retried(int i) async {
          r.jobs.request(song(i), _req(['new']), w2, retry: true);
          await r.jobs.whenIdle();
          return sentLines(r.runner.calls.last);
        }

        test('past 20 lose their lyrics, keep the failure, and are not sent '
            'again when shown', () async {
          for (var i = 0; i < 21; i++) {
            await fail(i);
          }
          final shown = r.jobs.statuses[song(0)];
          expect(shown, isA<JobFailed>());
          r.jobs.request(song(0), _req(['new']), w2);
          await r.jobs.whenIdle();
          expect(r.runner.calls, hasLength(21));
          expect(r.jobs.statuses[song(0)], shown);
          // "Thử lại" builds the job from the request of now.
          expect(await retried(0), ['new']);
        });

        test('only the oldest past 20 is dropped', () async {
          for (var i = 0; i < 21; i++) {
            await fail(i);
          }
          expect(await retried(1), ['old1']);
          expect(await retried(0), ['new']);
        });

        test('a marked forced run is retried as a forced run', () async {
          await r.store.replace(
            TranslationCacheRow(
              key: (contentHash: 's0', installId: _a, targetLang: to),
              sourceLang: null,
              lines: const {'new': 'x'},
              settingsJson: '{}',
              complete: true,
              createdAt: 1,
            ),
          );
          r.jobs.request(song(0), _req(['new']), w1, forced: true);
          await r.jobs.whenIdle();
          r.jobs.release(song(0), w1);
          for (var i = 1; i < 21; i++) {
            await fail(i);
          }
          final before = r.runner.calls.length;
          expect(await retried(0), ['new']);
          expect(r.runner.calls, hasLength(before + 1));
        });

        test('a plugin left with only a mark is still watched', () async {
          r.services.plugins['plugin-b'] = snapshotOf(
            'plugin-b',
            languages: [to],
          );
          r.runner.answer(
            'plugin-b',
            name,
            const RunFailed(RunFailReason.timeout),
          );
          await fail(0);
          r.service = 'plugin-b';
          for (var i = 1; i < 21; i++) {
            r.jobs.request(
              keyOf('s$i', install: 'plugin-b', to: to),
              _req(['b$i']),
              w2,
            );
            await r.jobs.whenIdle();
            r.jobs.release(keyOf('s$i', install: 'plugin-b', to: to), w2);
          }
          // Another run of A ends: its watch is looked at again.
          r.service = _a;
          r.runner.on(
            _a,
            name,
            (q, _) => const RunCancelled(RunCancelReason.caller),
          );
          r.jobs.request(song(99), _req(['z']), w1);
          await r.jobs.whenIdle();
          expect(r.services.isWatching(_a), isTrue);
          r.services.saveConfig(_a);
          await pumpEventQueue();
          expect(r.jobs.statuses[song(0)], isNull);
        });

        test('a watched one is never dropped', () async {
          await fail(0, keep: true);
          for (var i = 1; i < 23; i++) {
            await fail(i);
          }
          expect(await retried(0), ['old0']);
        });

        test('a settings save clears the mark too', () async {
          for (var i = 0; i < 23; i++) {
            await fail(i);
          }
          final before = r.changes;
          r.services.saveConfig(_a);
          await pumpEventQueue();
          expect(r.changes - before, 1, reason: '3 marks, 20 jobs');
          expect(r.jobs.statuses, isEmpty);
          expect(r.services.isWatching(_a), isFalse);
        });
      });
    }
  });

  group('the gate', () {
    test(
      'two songs requested never run at once, first come first served',
      () async {
        final hand = HandRuns();
        rig.runner.on(_a, 'translate.lines', hand.call);
        rig.jobs.request(keyOf('h1'), _req(['a']), w1);
        rig.jobs.request(keyOf('h2'), _req(['b']), w2);
        await pumpEventQueue();
        expect(hand.running.map(sentLines), [
          ['a'],
        ]);
        hand.answer(translated);
        await pumpEventQueue();
        expect(hand.running.map(sentLines), [
          ['b'],
        ]);
        hand.answer(translated);
        await rig.jobs.whenIdle();
        expect(rig.runner.maxInFlight, 1);
        expect(rig.runner.calls, hasLength(2));
      },
    );

    test('a queued job nobody wants any more is never sent', () async {
      final hand = HandRuns();
      rig.runner.on(_a, 'translate.lines', hand.call);
      rig.jobs.request(keyOf('h1'), _req(['a']), w1);
      rig.jobs.request(keyOf('h2'), _req(['b']), w2);
      await pumpEventQueue();
      rig.jobs.release(keyOf('h2'), w2);
      hand.answer(translated);
      await rig.jobs.whenIdle();
      expect(rig.runner.calls.map(sentLines), [
        ['a'],
      ]);
      expect(rig.jobs.statuses, isEmpty);
      expect(
        await row((contentHash: 'h2', installId: _a, targetLang: 'vi')),
        isNull,
      );
    });

    test(
      'switching translation off drops the unsent chunks, keeps the sent',
      () async {
        final hand = HandRuns();
        rig.runner.on(_a, 'translate.lines', hand.call);
        rig.jobs.request(_key, _req(['a', 'b', 'c', 'd']), w1);
        await pumpEventQueue();
        rig.on = false;
        hand.answer(translated);
        await rig.jobs.whenIdle();
        expect(rig.runner.calls, hasLength(1));
        final saved = (await row())!;
        expect(saved.lines.keys, ['a', 'b']);
        expect(saved.complete, isFalse);
        expect(rig.jobs.statuses, isEmpty);
      },
    );
  });

  group('a sent chunk is never lost', () {
    test(
      'the song changes during chunk 1: chunk 1 cached, chunk 2 not sent',
      () async {
        final hand = HandRuns();
        rig.runner.on(_a, 'translate.lines', hand.call);
        rig.jobs.request(_key, _req(['a', 'b', 'c', 'd']), w1);
        await pumpEventQueue();
        rig.jobs.release(_key, w1);
        hand.answer(translated);
        await rig.jobs.whenIdle();
        expect(rig.runner.calls, hasLength(1));
        final saved = (await row())!;
        expect(saved.lines, {'a': 'T:a', 'b': 'T:b'});
        expect(saved.complete, isFalse);
      },
    );

    test('every view gone mid-chunk: the chunk is cached and the row '
        'completed', () async {
      final hand = HandRuns();
      rig.runner.on(_a, 'translate.lines', hand.call);
      rig.jobs.request(_key, _req(['a', 'b']), w1);
      rig.jobs.request(_key, _req(['a', 'b']), w2);
      await pumpEventQueue();
      rig.jobs.release(_key, w1);
      rig.jobs.release(_key, w2);
      hand.answer(translated);
      await rig.jobs.whenIdle();
      final saved = (await row())!;
      expect(saved.lines, {'a': 'T:a', 'b': 'T:b'});
      expect(saved.complete, isTrue);
    });

    test(
      'killed after chunk 1 of 3: a new engine sends only chunks 2 and 3',
      () async {
        final hand = HandRuns();
        rig.runner.on(_a, 'translate.lines', hand.call);
        rig.jobs.request(_key, _req(['a', 'b', 'c', 'd', 'e']), w1);
        await pumpEventQueue();
        hand.answer(translated); // chunk 1 is cached
        await pumpEventQueue();
        expect(hand.running.map(sentLines), [
          ['c', 'd'],
        ]);
        rig.jobs.dispose(); // the app dies with chunk 2 in flight
        hand.answer(translated);
        await pumpEventQueue();
        expect((await row())!.lines.keys, ['a', 'b']);

        rig.runner.calls.clear();
        rig.runner.on(_a, 'translate.lines', (r, _) => translated(r));
        rig.jobs = rig.newEngine();
        rig.jobs.request(_key, _req(['a', 'b', 'c', 'd', 'e']), w1);
        await rig.jobs.whenIdle();
        expect(rig.runner.calls.map(sentLines), [
          ['c', 'd'],
          ['e'],
        ]);
        expect((await row())!.complete, isTrue);
      },
    );

    test('a disposed engine writes nothing and notifies nobody', () async {
      final hand = HandRuns();
      rig.runner.on(_a, 'translate.lines', hand.call);
      rig.jobs.request(_key, _req(['a']), w1);
      await pumpEventQueue();
      final before = rig.changes;
      rig.jobs.dispose();
      hand.answer(translated);
      await pumpEventQueue();
      expect(rig.changes, before);
      expect(await row(), isNull);
    });
  });

  group('failures', () {
    test('chunk 2 of 3 fails: the failure stays, nothing retries by itself, '
        'a retry sends only chunks 2 and 3', () async {
      var n = 0;
      rig.runner.on(_a, 'translate.lines', (r, _) {
        n++;
        return n == 2
            ? const RunScriptError(RunErrorKind.server, 'x')
            : translated(r);
      });
      rig.jobs.request(_key, _req(['a', 'b', 'c', 'd', 'e']), w1);
      await rig.jobs.whenIdle();
      expect(
        rig.jobs.statuses[_key],
        const JobFailed(TranslationFailure.server(), version: 1),
      );
      expect(rig.runner.calls, hasLength(2));
      expect((await row())!.lines.keys, ['a', 'b']);

      // Asking again (a view comes back) does not bill again.
      rig.jobs.request(_key, _req(['a', 'b', 'c', 'd', 'e']), w2);
      await rig.jobs.whenIdle();
      expect(rig.runner.calls, hasLength(2));

      rig.jobs.request(_key, _req(['a', 'b', 'c', 'd', 'e']), w1, retry: true);
      await rig.jobs.whenIdle();
      expect(rig.runner.calls.skip(2).map(sentLines), [
        ['c', 'd'],
        ['e'],
      ]);
      expect(rig.jobs.statuses, isEmpty);
      expect((await row())!.complete, isTrue);
    });

    test(
      'RunBusy is sent again once, a second one is a server failure',
      () async {
        rig.runner.answerInOrder(_a, 'translate.lines', [
          const RunBusy(),
          const RunBusy(),
        ]);
        rig.jobs.request(_key, _req(['a']), w1);
        await rig.jobs.whenIdle();
        expect(rig.runner.calls, hasLength(2));
        expect(
          rig.jobs.statuses[_key],
          const JobFailed(TranslationFailure.server(), version: 1),
        );
      },
    );

    test('RunBusy then a good answer succeeds', () async {
      var n = 0;
      rig.runner.on(_a, 'translate.lines', (r, _) {
        n++;
        return n == 1 ? const RunBusy() : translated(r);
      });
      rig.jobs.request(_key, _req(['a']), w1);
      await rig.jobs.whenIdle();
      expect(rig.runner.calls, hasLength(2));
      expect((await row())!.complete, isTrue);
      expect(rig.jobs.statuses, isEmpty);
    });

    test(
      'RunPaused is rateLimited until the pause ends, nothing cached',
      () async {
        final until = rig.clock.add(const Duration(minutes: 2));
        rig.runner.answer(_a, 'translate.lines', RunPaused(until));
        rig.jobs.request(_key, _req(['a']), w1);
        await rig.jobs.whenIdle();
        expect(
          rig.jobs.statuses[_key],
          JobFailed(TranslationFailure.rateLimited(until), version: 1),
        );
        expect(await row(), isNull);
      },
    );

    test(
      'an echo with a fetch failure is a failure and is not cached',
      () async {
        rig.runner.on(
          _a,
          'translate.lines',
          (r, _) => RunOk(
            echoed(r).outputJson,
            fetchFailure: const FetchFailureInfo(
              kind: FetchFailureKind.network,
            ),
          ),
        );
        rig.jobs.request(_key, _req(['a']), w1);
        await rig.jobs.whenIdle();
        expect(
          rig.jobs.statuses[_key],
          const JobFailed(TranslationFailure.network(), version: 1),
        );
        expect(await row(), isNull);
      },
    );

    test('a removed plugin is pluginGone and nothing is sent', () async {
      rig.services.plugins[_a] = null;
      rig.jobs.request(_key, _req(['a']), w1);
      await rig.jobs.whenIdle();
      expect(rig.runner.calls, isEmpty);
      expect(
        rig.jobs.statuses[_key],
        const JobFailed(TranslationFailure.pluginGone()),
      );
    });

    test(
      'a database read failure is a failure with a retry, never a crash',
      () async {
        await rig.dispose();
        rig = newRig(cache: (db) => BrokenCacheStore(db));
        rig.jobs.request(_key, _req(['a']), w1);
        await rig.jobs.whenIdle();
        expect(rig.runner.calls, isEmpty);
        expect(
          rig.jobs.statuses[_key],
          const JobFailed(TranslationFailure.server()),
        );
      },
    );

    test('a plugin read failure is a failure, never a crash', () async {
      rig.services.failSnapshot = true;
      rig.jobs.request(_key, _req(['a']), w1);
      await rig.jobs.whenIdle();
      expect(
        rig.jobs.statuses[_key],
        const JobFailed(TranslationFailure.server()),
      );
    });

    test(
      'a failure is bound to the plugin version: a newer one tries again',
      () async {
        rig.runner.answer(
          _a,
          'translate.lines',
          const RunScriptError(RunErrorKind.server, 'x'),
        );
        rig.jobs.request(_key, _req(['a']), w1);
        await rig.jobs.whenIdle();
        rig.jobs.request(_key, _req(['a']), w1);
        await rig.jobs.whenIdle();
        expect(rig.runner.calls, hasLength(1), reason: 'same version: sticky');

        rig.services.plugins[_a] = snapshotOf(_a, version: 2, maxLines: 2);
        rig.jobs.request(_key, _req(['a']), w1);
        await rig.jobs.whenIdle();
        expect(rig.runner.calls, hasLength(2));
        expect(
          rig.jobs.statuses[_key],
          const JobFailed(TranslationFailure.server(), version: 2),
        );
      },
    );
  });

  group('the plugin is switched mid-job', () {
    test('RunCancelled(pluginChanged): the partial of the old version is not '
        'reused and the chunk is sent again', () async {
      var n = 0;
      rig.runner.on(_a, 'translate.lines', (r, _) {
        n++;
        if (n == 2) return const RunCancelled(RunCancelReason.pluginChanged);
        return translated(r, detected: n == 1 ? 'ja' : 'en');
      });
      rig.jobs.request(_key, _req(['a', 'b', 'c', 'd']), w1);
      await rig.jobs.whenIdle();
      expect(rig.runner.calls.map(sentLines), [
        ['a', 'b'],
        ['c', 'd'],
        ['c', 'd'],
      ]);
      final saved = (await row())!;
      expect(saved.complete, isTrue);
      // A tie between 'ja' (old partial) and 'en' would have kept 'ja'.
      expect(saved.sourceLang, 'en');
      expect(rig.jobs.statuses, isEmpty);
    });

    test('a plugin that keeps being switched ends with a failure', () async {
      rig.runner.answer(
        _a,
        'translate.lines',
        const RunCancelled(RunCancelReason.pluginChanged),
      );
      rig.jobs.request(_key, _req(['a']), w1);
      await rig.jobs.whenIdle();
      expect(rig.runner.calls, hasLength(3));
      expect(
        rig.jobs.statuses[_key],
        const JobFailed(TranslationFailure.server(), version: 1),
      );
    });

    test(
      'a version change between chunks sends nothing for the old plan',
      () async {
        final hand = HandRuns();
        rig.runner.on(_a, 'translate.lines', hand.call);
        rig.jobs.request(_key, _req(['a', 'b', 'c', 'd']), w1);
        await pumpEventQueue();
        rig.services.plugins[_a] = snapshotOf(
          _a,
          version: 2,
          maxLines: 2,
          settings: '{"pluginVersion":2}',
        );
        hand.answer((r) => translated(r, detected: 'ja'));
        await pumpEventQueue();
        expect(hand.running.map(sentLines), [
          ['c', 'd'],
        ]);
        hand.answer((r) => translated(r, detected: 'en'));
        await rig.jobs.whenIdle();
        final saved = (await row())!;
        expect(saved.sourceLang, 'en');
        // The row keeps the first chunk's settings, so a row that mixes two
        // plugin versions reads as differing and "Dịch lại" is offered.
        expect(saved.settingsJson, '{"pluginVersion":1}');
      },
    );
  });

  group('saving the plugin settings', () {
    test('retries the failed song exactly once, the failure stays until it '
        'answers', () async {
      final hand = HandRuns();
      var n = 0;
      rig.runner.on(_a, 'translate.lines', (r, c) {
        n++;
        return n == 1
            ? const RunScriptError(RunErrorKind.auth, 'x')
            : hand.call(r, c);
      });
      rig.jobs.request(_key, _req(['a']), w1);
      await rig.jobs.whenIdle();
      expect(
        rig.jobs.statuses[_key],
        const JobFailed(TranslationFailure.badKey(), version: 1),
      );
      // Opening the plugin page again is not a save: no retry.
      await pumpEventQueue();
      expect(rig.runner.calls, hasLength(1));

      rig.services.saveConfig(_a);
      await pumpEventQueue();
      expect(rig.runner.calls, hasLength(2));
      expect(rig.jobs.statuses[_key], isA<JobFailed>());
      hand.answer(translated);
      await rig.jobs.whenIdle();
      expect(rig.jobs.statuses, isEmpty);
      expect((await row())!.complete, isTrue);

      rig.services.saveConfig(_a);
      await pumpEventQueue();
      expect(rig.runner.calls, hasLength(2));
      expect(rig.services.isWatching(_a), isFalse);
    });

    test('a retry that fails again waits for the next save', () async {
      rig.runner.answer(
        _a,
        'translate.lines',
        const RunScriptError(RunErrorKind.auth, 'x'),
      );
      rig.jobs.request(_key, _req(['a']), w1);
      await rig.jobs.whenIdle();
      rig.services.saveConfig(_a);
      await pumpEventQueue();
      await rig.jobs.whenIdle();
      expect(rig.runner.calls, hasLength(2));
      await pumpEventQueue();
      expect(rig.runner.calls, hasLength(2));
      rig.services.saveConfig(_a);
      await pumpEventQueue();
      await rig.jobs.whenIdle();
      expect(rig.runner.calls, hasLength(3));
    });

    test('a failed song nobody looks at is forgotten, not billed', () async {
      rig.runner.answer(
        _a,
        'translate.lines',
        const RunScriptError(RunErrorKind.auth, 'x'),
      );
      rig.jobs.request(_key, _req(['a']), w1);
      await rig.jobs.whenIdle();
      rig.jobs.release(_key, w1);
      rig.services.saveConfig(_a);
      await pumpEventQueue();
      expect(rig.runner.calls, hasLength(1));
      expect(rig.jobs.statuses, isEmpty);
    });

    test('a save while the chunk runs keeps it; if it then fails it is tried '
        'once more', () async {
      final hand = HandRuns();
      rig.runner.on(_a, 'translate.lines', hand.call);
      rig.jobs.request(_key, _req(['a']), w1);
      await pumpEventQueue();
      rig.services.saveConfig(_a);
      await pumpEventQueue();
      expect(rig.runner.calls, hasLength(1), reason: 'running chunk is kept');
      hand.answer((_) => const RunScriptError(RunErrorKind.auth, 'x'));
      await pumpEventQueue();
      expect(rig.runner.calls, hasLength(2));
      hand.answer(translated);
      await rig.jobs.whenIdle();
      expect(rig.jobs.statuses, isEmpty);
      expect((await row())!.complete, isTrue);
    });

    test(
      'a save while the chunk runs and succeeds sends nothing more',
      () async {
        final hand = HandRuns();
        rig.runner.on(_a, 'translate.lines', hand.call);
        rig.jobs.request(_key, _req(['a']), w1);
        await pumpEventQueue();
        rig.services.saveConfig(_a);
        await pumpEventQueue();
        hand.answer(translated);
        await rig.jobs.whenIdle();
        expect(rig.runner.calls, hasLength(1));
      },
    );
  });

  group('a forced re-run', () {
    Future<void> saveOld() => rig.store.replace(
      TranslationCacheRow(
        key: _cacheKey,
        sourceLang: 'ja',
        lines: const {'a': 'OLD'},
        settingsJson: '{}',
        complete: true,
        createdAt: 1,
      ),
    );

    test(
      'ignores the cache, keeps the old row until done, then replaces it',
      () async {
        await saveOld();
        final hand = HandRuns();
        rig.runner.on(_a, 'translate.lines', hand.call);
        rig.jobs.request(_key, _req(['a']), w1, forced: true);
        await pumpEventQueue();
        expect(rig.runner.calls.map(sentLines), [
          ['a'],
        ]);
        expect(
          rig.jobs.statuses[_key],
          const JobRunning(0, 1, forced: true, linesDone: 0, linesTotal: 1),
        );
        expect((await row())!.lines, {'a': 'OLD'});
        hand.answer(translated);
        await rig.jobs.whenIdle();
        final saved = (await row())!;
        expect(saved.lines, {'a': 'T:a'});
        expect(saved.complete, isTrue);
        expect(rig.jobs.statuses, isEmpty);
      },
    );

    test('can be cancelled while unfinished: the run is cancelled, the old '
        'row stays', () async {
      await saveOld();
      rig.runner.blockUntilCancelled(_a, 'translate.lines');
      rig.jobs.request(_key, _req(['a']), w1, forced: true);
      await pumpEventQueue();
      rig.jobs.cancelForced(_key);
      expect(rig.jobs.statuses, isEmpty);
      await rig.jobs.whenIdle();
      expect(rig.runner.cancelled, hasLength(1));
      expect((await row())!.lines, {'a': 'OLD'});
    });

    test('a normal run is never cancelled by translation', () async {
      rig.runner.blockUntilCancelled(_a, 'translate.lines');
      rig.jobs.request(_key, _req(['a']), w1);
      await pumpEventQueue();
      rig.jobs.cancelForced(_key);
      rig.jobs.release(_key, w1);
      await pumpEventQueue();
      expect(rig.runner.cancelled, isEmpty);
      expect(rig.jobs.statuses[_key], isA<JobRunning>());
    });

    test('a failed forced run leaves the old row', () async {
      await saveOld();
      rig.runner.answer(
        _a,
        'translate.lines',
        const RunScriptError(RunErrorKind.quota, 'x'),
      );
      rig.jobs.request(_key, _req(['a']), w1, forced: true);
      await rig.jobs.whenIdle();
      expect(
        rig.jobs.statuses[_key],
        const JobFailed(TranslationFailure.quota(), version: 1, forced: true),
      );
      expect((await row())!.lines, {'a': 'OLD'});
    });

    test('retry after a failed forced run stays forced and replaces the row '
        'only when complete', () async {
      await saveOld();
      var n = 0;
      rig.runner.on(_a, 'translate.lines', (r, _) {
        n++;
        return n == 1
            ? const RunScriptError(RunErrorKind.server, 'x')
            : translated(r);
      });
      rig.jobs.request(_key, _req(['a']), w1, forced: true);
      await rig.jobs.whenIdle();
      expect(rig.jobs.statuses[_key], isA<JobFailed>());
      expect((await row())!.lines, {'a': 'OLD'});

      rig.jobs.request(_key, _req(['a']), w1, retry: true);
      await rig.jobs.whenIdle();
      expect(rig.runner.calls, hasLength(2));
      expect((await row())!.lines, {'a': 'T:a'});
      expect(rig.jobs.statuses, isEmpty);
    });

    test('a retry keeps the other watcher of the failed job', () async {
      var n = 0;
      final hand = HandRuns();
      rig.runner.on(_a, 'translate.lines', (r, c) {
        n++;
        return n == 1
            ? const RunScriptError(RunErrorKind.server, 'x')
            : hand.call(r, c);
      });
      final lines = ['a', 'b', 'c', 'd'];
      rig.jobs.request(_key, _req(lines), w1);
      rig.jobs.request(_key, _req(lines), w2);
      await rig.jobs.whenIdle();
      rig.jobs.request(_key, _req(lines), w1, retry: true);
      await pumpEventQueue();
      rig.jobs.release(_key, w1);
      hand.answer(translated);
      await pumpEventQueue();
      // w2 still wants the second chunk.
      expect(hand.running.map(sentLines), [
        ['c', 'd'],
      ]);
      hand.answer(translated);
      await rig.jobs.whenIdle();
      expect((await row())!.complete, isTrue);
    });

    test('a user retry shows running at once, not the old failure', () async {
      var n = 0;
      final hand = HandRuns();
      rig.runner.on(_a, 'translate.lines', (r, c) {
        n++;
        return n == 1
            ? const RunScriptError(RunErrorKind.server, 'x')
            : hand.call(r, c);
      });
      rig.jobs.request(_key, _req(['a']), w1, forced: true);
      await rig.jobs.whenIdle();
      expect(rig.jobs.statuses[_key], isA<JobFailed>());
      rig.jobs.request(_key, _req(['a']), w1, retry: true);
      expect(rig.jobs.statuses[_key], isA<JobRunning>());
      await pumpEventQueue();
      expect(
        rig.jobs.statuses[_key],
        const JobRunning(0, 1, forced: true, linesDone: 0, linesTotal: 1),
      );
      hand.answer(translated);
      await rig.jobs.whenIdle();
    });

    test('a forced run spanning a settings change keeps the first chunk '
        'settings', () async {
      final hand = HandRuns();
      rig.runner.on(_a, 'translate.lines', hand.call);
      rig.jobs.request(_key, _req(['a', 'b', 'c', 'd']), w1, forced: true);
      await pumpEventQueue();
      rig.services.plugins[_a] = snapshotOf(
        _a,
        maxLines: 2,
        settings: '{"pluginVersion":1,"model":"x"}',
      );
      hand.answer(translated);
      await pumpEventQueue();
      hand.answer(translated);
      await rig.jobs.whenIdle();
      final saved = (await row())!;
      expect(saved.complete, isTrue);
      expect(saved.settingsJson, '{"pluginVersion":1}');
    });

    group('finished chunks of an unfinished run', () {
      final lines = ['a', 'b', 'c', 'd'];

      test('every view gone: the chunk in flight is kept, no new chunk is '
          'sent, and the next run sends only the rest', () async {
        await saveOld();
        final hand = HandRuns();
        rig.runner.on(_a, 'translate.lines', hand.call);
        rig.jobs.request(_key, _req(lines), w1, forced: true);
        await pumpEventQueue();
        rig.jobs.release(_key, w1);
        hand.answer(translated);
        await rig.jobs.whenIdle();
        expect(rig.runner.calls.map(sentLines), [
          ['a', 'b'],
        ]);
        expect((await row())!.lines, {'a': 'OLD'});

        rig.runner.on(_a, 'translate.lines', (r, _) => translated(r));
        rig.jobs.request(_key, _req(lines), w1, forced: true);
        await rig.jobs.whenIdle();
        expect(rig.runner.calls.skip(1).map(sentLines), [
          ['c', 'd'],
        ]);
        expect((await row())!.lines, {
          'a': 'T:a',
          'b': 'T:b',
          'c': 'T:c',
          'd': 'T:d',
        });
      });

      test(
        'a failure then a retry does not send the finished chunk again',
        () async {
          var n = 0;
          rig.runner.on(_a, 'translate.lines', (r, _) {
            n++;
            return n == 2
                ? const RunScriptError(RunErrorKind.server, 'x')
                : translated(r);
          });
          rig.jobs.request(_key, _req(lines), w1, forced: true);
          await rig.jobs.whenIdle();
          rig.jobs.request(_key, _req(lines), w1, retry: true);
          await rig.jobs.whenIdle();
          expect(rig.runner.calls.map(sentLines), [
            ['a', 'b'],
            ['c', 'd'],
            ['c', 'd'],
          ]);
          expect((await row())!.complete, isTrue);
        },
      );

      test('another plugin version or other settings drops them', () async {
        var n = 0;
        rig.runner.on(_a, 'translate.lines', (r, _) {
          n++;
          return n == 2
              ? const RunScriptError(RunErrorKind.server, 'x')
              : translated(r);
        });
        rig.jobs.request(_key, _req(lines), w1, forced: true);
        await rig.jobs.whenIdle();
        rig.services.plugins[_a] = snapshotOf(
          _a,
          version: 1,
          maxLines: 2,
          settings: '{"pluginVersion":1,"model":"x"}',
        );
        rig.jobs.request(_key, _req(lines), w1, retry: true);
        await rig.jobs.whenIdle();
        expect(rig.runner.calls.map(sentLines), [
          ['a', 'b'],
          ['c', 'd'],
          ['a', 'b'],
          ['c', 'd'],
        ]);
      });
    });
  });
}
