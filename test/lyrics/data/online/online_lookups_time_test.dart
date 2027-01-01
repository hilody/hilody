import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../../database/support/test_db.dart';
import '../../support/fake_plugin_runner.dart';
import '../../support/online_lookup_rig.dart';

void main() {
  late LookupRig r;
  setUp(() async {
    r = LookupRig();
    final source = await addSource(r.db);
    await addTrack(r.db, source, locator: 'a.flac');
    await addTrack(r.db, source, locator: 'b.flac');
  });
  tearDown(() => r.dispose());

  final target = songTarget(item: ownItem);
  final jobKey = target.jobKey;

  group('time passes during a walk', () {
    final answers = <(String, RunOutcome)>[
      ('times out', const RunFailed(RunFailReason.timeout)),
      ('misses', searchAnswer([])),
      // Of another length: the own source is still asked for a better one.
      (
        'finds',
        searchAnswer([
          searchItem(id: 'x', lyrics: inlineLyrics, durationMs: 202000),
        ]),
      ),
    ];
    for (final (name, answer) in answers) {
      test('the source is busy, LRCLIB $name after 31 s: not stuck', () async {
        r.sources = [ownSource(), fakeSource('a')];
        r.sourceLyrics.answer('own', const RunBusy());
        final gate = Completer<RunOutcome>();
        r.runner.on('a', 'lyrics.search', (_, _) => gate.future);
        r.lookups.watch(target);
        await r.settle();
        r.clock = r.clock.add(const Duration(seconds: 31));
        gate.complete(answer);
        await r.settle();
        expect(await r.isStuck(target), isFalse);
        // The end waits one second, then the source is asked again.
        expect(r.outcomes[jobKey]!.wakeAt, r.clock.add(minWake));
        r.clock = r.clock.add(const Duration(seconds: 2));
        expect((await r.resolve(target)).sourcesToAsk, contains('own'));
      });

      test('the backoff of the source ends while LRCLIB $name: the source is '
          'asked in that walk', () async {
        r.sources = [ownSource(), fakeSource('a')];
        r.backoff.failed('own', network: true);
        r.clock = r.clock.add(const Duration(seconds: 55));
        final gate = Completer<RunOutcome>();
        r.runner.on('a', 'lyrics.search', (_, _) => gate.future);
        r.lookups.watch(target);
        await r.settle();
        expect(r.sourceLyrics.callsOf('own'), 0);
        r.clock = r.clock.add(const Duration(seconds: 10));
        gate.complete(answer);
        await r.settle();
        expect(await r.isStuck(target), isFalse);
        // The rule is asked anew after every answer: the source, whose wait
        // is over by now, is asked by the same walk.
        expect(r.sourceLyrics.callsOf('own'), 1);
        // Ten minutes later only a source that failed is still to ask.
        r.clock = r.clock.add(const Duration(minutes: 10));
        expect(
          (await r.resolve(target)).sourcesToAsk,
          answer is RunFailed ? ['a'] : isEmpty,
        );
      });
    }

    test(
      'a database failure end is kept, not dropped as it is recorded',
      () async {
        r.sources = [fakeSource('a')];
        final gate = Completer<RunOutcome>();
        r.runner.on('a', 'lyrics.search', (_, _) => gate.future);
        r.lookups.watch(songTarget());
        await r.settle();
        await r.db.close();
        gate.complete(searchAnswer([]));
        await r.settle();
        expect(r.outcomes[songTarget().jobKey], isA<LookupFailed>());
      },
    );
  });

  test(
    'a source still marked paused after its time waits 30 s, not 1 s',
    () async {
      final past = r.clock.subtract(const Duration(minutes: 1));
      r.sources = [
        ownSource(problem: SourceProblem.paused, pausedUntil: past),
        fakeSource('a'),
      ];
      r.runner.answer('a', 'lyrics.search', const RunBusy());
      r.lookups.watch(target);
      await r.settle();
      expect(r.outcomes[jobKey]!.wakeAt, r.clock.add(stalePauseRetry));
      expect((await r.resolve(target)).wakeAt, r.clock.add(stalePauseRetry));
    },
  );

  group('who watches', () {
    test('a second track joins a running job with its own reject', () async {
      r.sources = [fakeSource('a')];
      final second = songTarget(id: 2);
      await r.rejects.add(
        const TrackId(2),
        providerId: 'a',
        remoteId: 'x',
        now: 1,
      );
      final gate = Completer<RunOutcome>();
      r.runner.on('a', 'lyrics.search', (_, _) => gate.future);
      final first = r.lookups.watch(songTarget());
      await r.settle();
      r.lookups.watch(second);
      first.release();
      gate.complete(searchAnswer([searchItem(id: 'x', lyrics: inlineLyrics)]));
      await r.settle();
      expect(await r.isStuck(second), isFalse);
    });

    for (var hops = 0; hops < 12; hops++) {
      for (var gap = 1; gap < 4; gap++) {
        test(
          'the walk ends $hops turns in, release, $gap turns, watch',
          () async {
            // The watch is queued before the release: the walk's last step may
            // fall in between. Whatever the order, the resolution (here
            // `restartIfIdle`) never leaves the job idle with a source to ask.
            final rig = LookupRig();
            addTearDown(rig.dispose);
            await addTrack(rig.db, await addSource(rig.db), locator: 'a.flac');
            rig.sources = [fakeSource('a')];
            final gate = Completer<RunOutcome>();
            rig.runner.on('a', 'lyrics.search', (_, _) => gate.future);
            final first = rig.lookups.watch(songTarget());
            await rig.settle();
            gate.complete(const RunBusy());
            for (var i = 0; i < hops; i++) {
              await Future<void>.value();
            }
            var left = gap;
            void hop() => --left == 0
                ? rig.lookups.watch(songTarget())
                : scheduleMicrotask(hop);
            scheduleMicrotask(hop);
            first.release();
            await rig.settle();
            await rig.restartIfIdle(songTarget());
            expect(await rig.isStuck(songTarget()), isFalse);
            expect(rig.runner.callsOf('a'), lessThan(3));
          },
        );
      }
    }

    test(
      'the second track leaves and comes back: its rejects are read',
      () async {
        r.sources = [fakeSource('a')];
        await r.rejects.add(
          const TrackId(2),
          providerId: 'a',
          remoteId: 'x',
          now: 1,
        );
        final gate = Completer<RunOutcome>();
        r.runner.on('a', 'lyrics.search', (_, _) => gate.future);
        r.lookups.watch(songTarget());
        await r.settle();
        r.lookups.watch(songTarget(id: 2)).release();
        gate.complete(
          searchAnswer([searchItem(id: 'x', lyrics: inlineLyrics)]),
        );
        await r.settle();
        r.lookups.watch(songTarget(id: 2));
        await r.restartIfIdle(songTarget(id: 2));
        expect(await r.isStuck(songTarget(id: 2)), isFalse);
      },
    );

    for (final (name, answer) in <(String, RunOutcome Function(DateTime))>[
      (
        'a 20-minute pause',
        (now) => RunPaused(now.add(const Duration(minutes: 20))),
      ),
      (
        'a 15-minute Retry-After',
        (_) => const RunScriptError(
          RunErrorKind.rateLimited,
          'rate limited',
          retryAfter: Duration(minutes: 15),
        ),
      ),
    ]) {
      test('over plain lyrics a source with $name is asked 3 times, then '
          'quiet', () async {
        final song = songTarget();
        r.sources = [fakeSource('a'), fakeSource('b')];
        await r.cache.putFound(
          song.cacheKey,
          'a',
          remoteId: 'x',
          plainText: 'words',
          now: r.nowMs,
        );
        r.runner.on('b', 'lyrics.search', (_, _) async => answer(r.clock));
        r.lookups.watch(song);
        await r.settle();
        // The song stays loaded: a recompute every 21 minutes, inside the rest.
        for (var i = 0; i < 3; i++) {
          r.clock = r.clock.add(const Duration(minutes: 21));
          await r.restartIfIdle(song);
        }
        expect(r.runner.callsOf('b', 'lyrics.search'), 3);
        r.clock = r.clock.add(const Duration(hours: 3));
        await r.settle();
        expect(r.runner.callsOf('b', 'lyrics.search'), 3);
        expect(r.lookups.runningJobs, 0);
        expect(r.timers.any((t) => t.isActive), isFalse);
      });
    }

    test('a rest that ends within a second of the record is kept one second '
        'longer', () async {
      final song = songTarget();
      r.sources = [fakeSource('a'), fakeSource('b')];
      await r.cache.putFound(
        song.cacheKey,
        'a',
        remoteId: 'x',
        plainText: 'words',
        now: r.nowMs,
      );
      for (var i = 0; i < 3; i++) {
        r.backoff.failedOver(song.jobKey, 'b');
      }
      // Half a second before the rest ends.
      r.clock = r.clock.add(
        const Duration(minutes: 15) - const Duration(milliseconds: 500),
      );
      r.lookups.watch(song);
      await r.settle();
      final end = r.outcomes[song.jobKey];
      expect(end, isNotNull);
      expect(end!.restEnd, r.clock.add(minWake));
    });

    test('a plain rebuild keeps the end and does not walk again', () async {
      r.sources = [ownSource()];
      r.sourceLyrics.answer('own', const RunBusy());
      final watch = r.lookups.watch(target);
      await r.settle();
      final end = r.outcomes[jobKey];
      expect(end, isNotNull);
      watch.release();
      r.lookups.watch(target);
      await r.settle();
      expect(r.sourceLyrics.callsOf('own'), 1);
      expect(r.outcomes[jobKey], same(end));
    });

    test('a plain rebuild after a find does not walk again', () async {
      r.sources = [fakeSource('a')];
      r.runner.answer(
        'a',
        'lyrics.search',
        searchAnswer([searchItem(id: 'x', lyrics: inlineLyrics)]),
      );
      final watch = r.lookups.watch(songTarget());
      await r.settle();
      watch.release();
      r.lookups.watch(songTarget());
      await r.settle();
      expect(r.runner.callsOf('a'), 1);
    });
  });

  group('a change under a walk that ends in a find', () {
    test('no end is published from the old rows between the walks', () async {
      r.sources = [ownSource(), fakeSource('a')];
      var own = 0;
      r.sourceLyrics.on(
        'own',
        (_) => own++ == 0 ? const RunBusy() : lyricsAnswer(),
      );
      final gate = Completer<RunOutcome>();
      var asked = 0;
      r.runner.on('a', 'lyrics.search', (_, _) {
        return asked++ == 0 ? gate.future : searchAnswer([]);
      });
      r.lookups.watch(target);
      await r.settle();
      await r.rejects.add(
        const TrackId(1),
        providerId: 'a',
        remoteId: 'r-x',
        now: 1,
      );
      r.lookups.recheck(jobKey);
      r.outcomeLog.clear();
      gate.complete(searchAnswer([searchItem(id: 'x', lyrics: inlineLyrics)]));
      await r.settle();
      // The first walk's end (the source was busy) is never published: the
      // second walk finds the source answering and the plugin closed.
      expect(
        [for (final m in r.outcomeLog) m[jobKey]].whereType<LookupFailed>(),
        isEmpty,
      );
      expect(await r.isStuck(target), isFalse);
    });
  });
}
