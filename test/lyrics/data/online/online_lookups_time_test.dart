import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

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
      ('finds', searchAnswer([searchItem(id: 'x', lyrics: inlineLyrics)])),
    ];
    for (final (name, answer) in answers) {
      test('the source is busy, LRCLIB $name after 31 s: not stuck', () async {
        r.sources = [ownSource(), fakeSource('a')];
        r.sourceLyrics.answer('own', const RunBusy());
        final gate = Completer<RunOutcome>();
        r.runner.on('a', 'search', (_, _) => gate.future);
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

      test('the backoff of the source ends while LRCLIB $name', () async {
        r.sources = [ownSource(), fakeSource('a')];
        r.backoff.failed('own', network: true);
        r.clock = r.clock.add(const Duration(seconds: 55));
        final gate = Completer<RunOutcome>();
        r.runner.on('a', 'search', (_, _) => gate.future);
        r.lookups.watch(target);
        await r.settle();
        r.clock = r.clock.add(const Duration(seconds: 10));
        gate.complete(answer);
        await r.settle();
        expect(await r.isStuck(target), isFalse);
        // The end must expire: ten minutes later the source is asked.
        r.clock = r.clock.add(const Duration(minutes: 10));
        expect((await r.resolve(target)).sourcesToAsk, contains('own'));
      });
    }

    test(
      'a database failure end is kept, not dropped as it is recorded',
      () async {
        r.sources = [fakeSource('a')];
        final gate = Completer<RunOutcome>();
        r.runner.on('a', 'search', (_, _) => gate.future);
        r.lookups.watch(songTarget());
        await r.settle();
        await r.db.close();
        gate.complete(searchAnswer([]));
        await r.settle();
        expect(r.outcomes[songTarget().jobKey], isA<LookupFailed>());
      },
    );
  });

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
      r.runner.on('a', 'search', (_, _) => gate.future);
      final first = r.lookups.watch(songTarget());
      await r.settle();
      r.lookups.watch(second);
      first.release();
      gate.complete(searchAnswer([searchItem(id: 'x', lyrics: inlineLyrics)]));
      await r.settle();
      expect(await r.isStuck(second), isFalse);
    });

    test('the walk ends between a release and the next watch', () async {
      // The last step of the walk may fall between a release and a watch that
      // come in different microtasks of one turn: whichever it is, the job
      // is not left idle with nothing recorded.
      for (var hops = 0; hops < 16; hops++) {
        final rig = LookupRig();
        addTearDown(rig.dispose);
        final source = await addSource(rig.db);
        await addTrack(rig.db, source, locator: 'a.flac');
        rig.sources = [fakeSource('a')];
        final gate = Completer<RunOutcome>();
        rig.runner.on('a', 'search', (_, _) => gate.future);
        final watch = rig.lookups.watch(songTarget());
        await rig.settle();
        scheduleMicrotask(() {});
        watch.release();
        gate.complete(
          searchAnswer([searchItem(id: 'x', lyrics: inlineLyrics)]),
        );
        // Rejected after the walk read its rejects: only a new walk sees it.
        await rig.rejects.add(
          const TrackId(1),
          providerId: 'a',
          remoteId: 'x',
          now: 1,
        );
        for (var i = 0; i < hops; i++) {
          await Future<void>.value();
        }
        rig.lookups.watch(songTarget());
        await rig.settle();
        expect(await rig.isStuck(songTarget()), isFalse, reason: 'hops=$hops');
      }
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
        'search',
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
      r.runner.on('a', 'search', (_, _) {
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
