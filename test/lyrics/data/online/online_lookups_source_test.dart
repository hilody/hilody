import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/lyrics/domain/lyrics_content_hash.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_target.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_candidate.dart';
import 'package:hilody/src/lyrics/domain/online/online_text.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../../database/support/test_db.dart';
import '../../support/fake_plugin_runner.dart';
import '../../support/online_lookup_rig.dart';

const _ownText = '[00:01.00] own words';

void main() {
  late LookupRig r;
  setUp(() async {
    r = LookupRig();
    // Track 1 is the one the lookups below are for (rejects need its row).
    await addTrack(r.db, await addSource(r.db), locator: 'a.flac');
  });
  tearDown(() => r.dispose());

  final target = songTarget(item: ownItem);
  final jobKey = target.jobKey;
  final tagKey = target.cacheKey;
  final itemKey = ownItem.cacheKey;

  Future<List<OnlineLyricsRow>> rows(String key) =>
      r.cache.readFresh(key, now: r.nowMs);

  /// A synced result of another length unless [durationMs] says so: the own
  /// source is still asked for a better one.
  void found(String id, {int durationMs = 202000}) => r.runner.answer(
    id,
    'lyrics.search',
    searchAnswer([
      searchItem(id: 'r-$id', lyrics: inlineLyrics, durationMs: durationMs),
    ]),
  );

  void miss(String id) =>
      r.runner.answer(id, 'lyrics.search', searchAnswer([]));

  /// Every source answers "no lyrics" and appends its id to [order].
  void trace(List<String> order, List<String> plugins) {
    for (final id in plugins) {
      r.runner.on(id, 'lyrics.search', (_, _) {
        order.add(id);
        return searchAnswer([]);
      });
    }
    r.sourceLyrics.on('own', (_) {
      order.add('own');
      return lyricsAnswer();
    });
  }

  Future<void> seedFound(String id, {int durationMs = 202000}) =>
      r.cache.putFound(
        tagKey,
        id,
        remoteId: 'r-$id',
        syncedText: inlineLyrics,
        remoteDurationMs: durationMs,
        now: r.nowMs,
      );

  group('the order of the questions', () {
    for (final (name, place, expected) in <(String, int, List<String>)>[
      ('first', 0, ['own', 'a', 'b']),
      ('in the middle', 1, ['a', 'own', 'b']),
      ('last', 3, ['a', 'b', 'c']),
    ]) {
      test('the own source $name is asked at its place', () async {
        final plugins = ['a', 'b', 'c'];
        for (final id in plugins) {
          r.runner.blockUntilCancelled(id, 'lyrics.search');
        }
        r.sourceLyrics.block('own');
        r.sources = [for (final id in plugins) fakeSource(id)]
          ..insert(place, ownSource());
        r.lookups.watch(target);
        await r.settle();
        expect({
          for (final c in r.runner.calls) c.installId,
          if (r.sourceLyrics.calls.isNotEmpty) 'own',
        }, expected.toSet());
      });
    }

    test('lyrics found above: the own source below is never asked', () async {
      r.sources = [
        for (final id in ['a', 'b', 'c']) fakeSource(id),
        ownSource(),
      ];
      found('a', durationMs: 200000);
      r.runner.blockUntilCancelled('b', 'lyrics.search');
      r.runner.blockUntilCancelled('c', 'lyrics.search');
      r.lookups.watch(target);
      await r.settle();
      expect(r.sourceLyrics.calls, isEmpty);
      expect([for (final x in await rows(tagKey)) x.providerId], ['a']);
      expect(r.outcomes, isEmpty);
    });

    test('unsearchable tags: only the own source is asked', () async {
      r.sources = [fakeSource('a'), ownSource()];
      r.sourceLyrics.answerLyrics('own', _ownText);
      r.lookups.watch(
        LookupTarget(
          trackId: const TrackId(1),
          query: const LyricsQuery(),
          item: ownItem,
        ),
      );
      await r.settle();
      expect(r.runner.calls, isEmpty);
      expect(r.sourceLyrics.callsOf('own'), 1);
    });

    test('a source that is off is not asked', () async {
      r.sources = [ownSource(enabled: false), fakeSource('a')];
      miss('a');
      r.lookups.watch(target);
      await r.settle();
      expect(r.sourceLyrics.calls, isEmpty);
    });
  });

  group('what the own source answers', () {
    test('lyrics are stored under the item key, with no duration', () async {
      r.sources = [ownSource()];
      r.sourceLyrics.answerLyrics('own', _ownText);
      r.lookups.watch(target);
      await r.settle();
      final row = (await rows(itemKey)).single;
      expect((row.providerId, row.remoteId), ('own', 'item-1'));
      expect(row.status, OnlineLyricsStatus.found);
      expect(row.remoteDurationMs, isNull);
      expect(await rows(tagKey), isEmpty);
      expect(r.sourceLyrics.calls.single.itemId, 'item-1');
    });

    for (final (name, outcome) in <(String, RunOutcome)>[
      ('no lyrics', lyricsAnswer()),
      (
        'a script that says the item is gone',
        const RunScriptError(RunErrorKind.unavailable, 'gone'),
      ),
      (
        'a script that cannot serve it',
        const RunScriptError(RunErrorKind.unsupported, 'no'),
      ),
    ]) {
      test('$name is a cached miss that closes the source', () async {
        r.sources = [ownSource()];
        r.sourceLyrics.answer('own', outcome);
        r.lookups.watch(target);
        await r.settle();
        final row = (await rows(itemKey)).single;
        expect(row.status, OnlineLyricsStatus.notFound);
        // Asked again only after a reset or a recheck, and then it is closed.
        r.lookups.recheck();
        await r.settle();
        expect(r.sourceLyrics.callsOf('own'), 1);
      });
    }

    test('a text the track refused is stored; nothing asks again', () async {
      r.sources = [ownSource()];
      r.sourceLyrics.answerLyrics('own', _ownText);
      final hash = lyricsContentHash(parseOnlineText(synced: _ownText)!.lines);
      await r.rejects.add(
        const TrackId(1),
        providerId: 'x',
        remoteId: 'y',
        contentHash: hash,
        now: 1,
      );
      r.lookups.watch(target);
      await r.settle();
      expect((await rows(itemKey)).single.status, OnlineLyricsStatus.found);
      r.lookups.recheck();
      await r.settle();
      expect(r.sourceLyrics.callsOf('own'), 1);
      expect(r.lookups.runningJobs, 0);
    });

    test('a cached LRCLIB result of this recording: the source is not asked, '
        'also above it', () async {
      r.sources = [ownSource(), fakeSource('a')];
      await seedFound('a', durationMs: 200000);
      r.lookups.watch(target);
      await r.settle();
      expect(r.sourceLyrics.calls, isEmpty);
    });

    test(
      'a cached LRCLIB result: the source above is asked, found swaps in',
      () async {
        r.sources = [ownSource(), fakeSource('a')];
        await seedFound('a');
        r.sourceLyrics.answerLyrics('own', _ownText);
        r.lookups.watch(target);
        await r.settle();
        expect(r.sourceLyrics.callsOf('own'), 1);
        expect(r.runner.calls, isEmpty);
        expect((await rows(itemKey)).single.status, OnlineLyricsStatus.found);
      },
    );

    test(
      'a cached LRCLIB result: a miss of the source stays, asked once',
      () async {
        r.sources = [ownSource(), fakeSource('a')];
        await seedFound('a');
        r.sourceLyrics.answerNone('own');
        r.lookups.watch(target);
        await r.settle();
        expect(
          (await rows(itemKey)).single.status,
          OnlineLyricsStatus.notFound,
        );
        r.lookups.recheck();
        await r.settle();
        expect(r.sourceLyrics.callsOf('own'), 1);
        expect(r.runner.calls, isEmpty);
      },
    );

    test(
      'a refused text of the source, LRCLIB open below: LRCLIB is asked',
      () async {
        r.sources = [ownSource(), fakeSource('a')];
        r.sourceLyrics.answerLyrics('own', _ownText);
        miss('a');
        await r.rejects.add(
          const TrackId(1),
          providerId: 'x',
          remoteId: 'y',
          contentHash: lyricsContentHash(
            parseOnlineText(synced: _ownText)!.lines,
          ),
          now: 1,
        );
        r.lookups.watch(target);
        await r.settle();
        expect(r.runner.callsOf('a'), 1);
        expect(r.sourceLyrics.callsOf('own'), 1);
        expect((await rows(itemKey)).single.status, OnlineLyricsStatus.found);
        expect(r.lookups.runningJobs, 0);
      },
    );

    test(
      'the source has no lyrics and LRCLIB finds: no end is recorded',
      () async {
        r.sources = [ownSource(), fakeSource('a')];
        r.sourceLyrics.answerNone('own');
        found('a');
        r.lookups.watch(target);
        await r.settle();
        expect(r.outcomes, isEmpty);
      },
    );

    test('a cached result above the source: nobody is asked', () async {
      r.sources = [fakeSource('a'), ownSource()];
      await seedFound('a', durationMs: 200000);
      r.lookups.watch(target);
      await r.settle();
      expect(r.sourceLyrics.calls, isEmpty);
      expect(r.runner.calls, isEmpty);
    });
  });

  group('the own source could not answer', () {
    final scenarios = <(String, RunOutcome)>[
      ('fails', const RunFailed(RunFailReason.timeout)),
      ('is busy', const RunBusy()),
      ('is paused', RunPaused(DateTime.utc(2026, 11, 23, 12, 5))),
      (
        'is unavailable',
        const RunUnavailable(RunUnavailableReason.notInstalled),
      ),
    ];
    for (final (name, outcome) in scenarios) {
      test(
        'it $name: the next source is asked, its find leaves the end',
        () async {
          r.sources = [ownSource(), fakeSource('a')];
          r.sourceLyrics.answer('own', outcome);
          found('a');
          r.lookups.watch(target);
          await r.settle();
          expect(r.runner.callsOf('a'), 1);
          expect([for (final x in await rows(tagKey)) x.providerId], ['a']);
          final end = r.outcomes[jobKey]!;
          // Over lyrics of another length the plugins count, as over plain
          // ones: they answered, and the end only keeps the source's retry.
          expect(end, isA<LookupNotFound>());
          expect(end.wakeAt, isNotNull);
          expect(end.wakeAt!.isAfter(r.clock), isTrue);
        },
      );

      test('it $name: the next source misses, the end is its own', () async {
        r.sources = [ownSource(), fakeSource('a')];
        r.sourceLyrics.answer('own', outcome);
        miss('a');
        r.lookups.watch(target);
        await r.settle();
        // The lyrics plugin answered "not found"; the source's trouble is
        // only its retry time.
        final end = r.outcomes[jobKey]!;
        expect(end, isA<LookupNotFound>());
        expect(end.wakeAt, isNotNull);
      });
    }

    test(
      'it fails and a plugin below fails too: the plugin failure shows',
      () async {
        r.sources = [ownSource(), fakeSource('a')];
        r.sourceLyrics.answer('own', const RunFailed(RunFailReason.timeout));
        r.runner.answer(
          'a',
          'lyrics.search',
          const RunFailed(RunFailReason.timeout),
        );
        r.lookups.watch(target);
        await r.settle();
        final end = r.outcomes[jobKey] as LookupFailed;
        expect(end.asked, 1);
        expect(end.wakeAt, isNotNull);
      },
    );

    test('with no plugin the end is the source\'s own', () async {
      r.sources = [ownSource()];
      r.sourceLyrics.answer('own', const RunFailed(RunFailReason.timeout));
      r.lookups.watch(target);
      await r.settle();
      expect(r.outcomes[jobKey], isA<LookupFailed>());
    });
  });

  group('changes under a walk', () {
    Future<void> reject(String provider, String remoteId) async {
      await r.rejects.add(
        const TrackId(1),
        providerId: provider,
        remoteId: remoteId,
        now: 1,
      );
      await r.cache.deleteRow(tagKey, provider);
    }

    final endings = <(String, RunOutcome)>[
      ('no lyrics', lyricsAnswer()),
      ('a refused text', lyricsAnswer(synced: _ownText)),
      ('a failure', const RunFailed(RunFailReason.timeout)),
      ('busy', const RunBusy()),
    ];
    for (final (name, ending) in endings) {
      final refusesText = name == 'a refused text';
      test('LRCLIB rejected while the source runs, the source ends with '
          '$name: LRCLIB is asked again', () async {
        r.sources = [ownSource(), fakeSource('a')];
        await seedFound('a');
        miss('a');
        final gate = r.sourceLyrics.block('own');
        final hash = lyricsContentHash(
          parseOnlineText(synced: _ownText)!.lines,
        );
        r.lookups.watch(target);
        await r.settle();
        expect(r.sourceLyrics.callsOf('own'), 1);
        await reject('a', 'r-a');
        await r.rejects.add(
          const TrackId(1),
          providerId: 'z',
          remoteId: 'z',
          contentHash: refusesText ? hash : null,
          now: 2,
        );
        r.lookups.recheck(jobKey);
        gate.complete(ending);
        await r.settle();
        expect(r.runner.callsOf('a'), 1, reason: 'LRCLIB asked again');
        expect(r.sourceLyrics.cancelled, 0);
        expect(r.lookups.runningJobs, 0);
      });
    }

    test('LRCLIB rows deleted during the run: asked again after it', () async {
      r.sources = [ownSource(), fakeSource('a')];
      await seedFound('a');
      miss('a');
      final gate = r.sourceLyrics.block('own');
      r.lookups.watch(target);
      await r.settle();
      await r.cache.deleteRow(tagKey, 'a');
      r.lookups.recheck();
      gate.complete(lyricsAnswer());
      await r.settle();
      expect(r.runner.callsOf('a'), 1);
      expect(r.lookups.runningJobs, 0);
    });

    test(
      'rows deleted after the job ended but before the driver let go',
      () async {
        r.sources = [fakeSource('a')];
        found('a');
        r.lookups.watch(songTarget());
        await r.settle();
        expect(r.runner.callsOf('a'), 1);
        expect(r.lookups.isIdle(songTarget().jobKey), isTrue);
        await r.cache.deleteRow(tagKey, 'a');
        r.lookups.recheck();
        await r.restartIfIdle(songTarget());
        expect(r.runner.callsOf('a'), 2);
      },
    );

    test(
      'a reject does not cancel the source\'s run; its answer is stored',
      () async {
        r.sources = [ownSource()];
        final gate = r.sourceLyrics.block('own');
        r.lookups.watch(target);
        await r.settle();
        r.lookups.recheck(jobKey);
        await r.settle();
        expect(r.sourceLyrics.cancelled, 0);
        gate.complete(lyricsAnswer(synced: _ownText));
        await r.settle();
        expect((await rows(itemKey)).single.status, OnlineLyricsStatus.found);
        expect(r.sourceLyrics.callsOf('own'), 1, reason: 'closed by its row');
      },
    );

    test(
      'an end is not published from the old snapshot between walks',
      () async {
        r.sources = [ownSource()];
        final gate = r.sourceLyrics.block('own');
        r.lookups.watch(target);
        await r.settle();
        r.lookups.recheck(jobKey);
        r.outcomeLog.clear();
        gate.complete(const RunFailed(RunFailReason.timeout));
        await r.settle();
        // The second walk finds the source in backoff and records one end.
        expect(r.outcomeLog, hasLength(1));
        expect(r.outcomes[jobKey], isA<LookupFailed>());
        expect(r.lookups.runningJobs, 0);
      },
    );

    test('its own writes never mark the job dirty: no endless walks', () async {
      r.sources = [ownSource(), fakeSource('a')];
      r.sourceLyrics.answerNone('own');
      miss('a');
      r.lookups.watch(target);
      await r.settle();
      expect(r.sourceLyrics.callsOf('own'), 1);
      expect(r.runner.callsOf('a'), 1);
    });

    test('a recheck while the job waits to start does nothing extra', () async {
      await r.dispose();
      r = LookupRig(debounce: const Duration(seconds: 1));
      r.sources = [fakeSource('a')];
      miss('a');
      r.lookups.watch(songTarget());
      r.lookups.recheck();
      r.lookups.recheck(songTarget().jobKey);
      expect(r.timers, hasLength(1));
      r.timers.single.fire();
      await r.settle();
      expect(r.runner.callsOf('a'), 1);
    });

    test(
      'a reset while dirty restarts once and leaves nothing running',
      () async {
        r.sources = [ownSource()];
        final gate = r.sourceLyrics.block('own');
        r.lookups.watch(target);
        await r.settle();
        r.lookups.recheck(jobKey);
        r.sourceLyrics.answerNone('own');
        r.lookups.reset();
        await r.settle();
        expect(r.sourceLyrics.cancelled, 1);
        expect(gate.isCompleted, isFalse);
        expect(r.lookups.runningJobs, 0);
        expect(
          (await rows(itemKey)).single.status,
          OnlineLyricsStatus.notFound,
        );
      },
    );

    test(
      'a database failure under a dirty job still ends and records',
      () async {
        r.sources = [ownSource()];
        final gate = r.sourceLyrics.block('own');
        r.lookups.watch(target);
        await r.settle();
        r.lookups.recheck(jobKey);
        await r.db.close();
        gate.complete(lyricsAnswer(synced: _ownText));
        await r.settle();
        expect(r.lookups.runningJobs, 0);
        expect(r.outcomes[jobKey], isA<LookupFailed>());
      },
    );
  });

  group('the sources change under a running walk', () {
    test('a new order cancels the run and the new order is used', () async {
      final order = <String>[];
      r.sources = [ownSource(), fakeSource('a')];
      trace(order, ['a']);
      final gate = r.sourceLyrics.block('own');
      r.lookups.watch(target);
      await r.settle();
      r.sources = [fakeSource('a'), ownSource()];
      r.sourceLyrics.on('own', (_) {
        order.add('own');
        return lyricsAnswer();
      });
      r.lookups.reset();
      await r.settle();
      expect(r.sourceLyrics.cancelled, 1);
      expect(gate.isCompleted, isFalse);
      expect(order, ['a', 'own']);
    });

    test('switching the source off cancels it; the plugins go on', () async {
      r.sources = [ownSource(), fakeSource('a')];
      r.sourceLyrics.block('own');
      miss('a');
      r.lookups.watch(target);
      await r.settle();
      r.sources = [ownSource(enabled: false), fakeSource('a')];
      r.lookups.reset();
      await r.settle();
      expect(r.sourceLyrics.cancelled, 1);
      expect(r.runner.callsOf('a'), 1);
      expect(r.sourceLyrics.callsOf('own'), 1);
    });
  });

  group('playback has not started', () {
    test('the source is held; the plugins are asked as usual', () async {
      r.started = false;
      r.sources = [ownSource(), fakeSource('a')];
      miss('a');
      r.lookups.watch(target);
      await r.settle();
      expect(r.sourceLyrics.calls, isEmpty);
      expect(r.runner.callsOf('a'), 1);
      expect(r.outcomes, isEmpty, reason: 'a held source is in no end');
    });

    test(
      'opening the gate asks the source once and swaps in its find',
      () async {
        r.started = false;
        r.sources = [ownSource(), fakeSource('a')];
        found('a');
        r.sourceLyrics.answerLyrics('own', _ownText);
        r.lookups.watch(target);
        await r.settle();
        expect(r.sourceLyrics.calls, isEmpty);
        r.started = true;
        r.lookups.recheck();
        await r.restartIfIdle(target);
        expect(r.sourceLyrics.callsOf('own'), 1);
        expect((await rows(itemKey)).single.status, OnlineLyricsStatus.found);
      },
    );

    test('opening the gate while LRCLIB runs: asked after it ends', () async {
      r.started = false;
      r.sources = [ownSource(), fakeSource('a')];
      final lrclib = Completer<RunOutcome>();
      r.runner.on('a', 'lyrics.search', (_, _) => lrclib.future);
      r.sourceLyrics.answerNone('own');
      r.lookups.watch(target);
      await r.settle();
      r.started = true;
      r.lookups.recheck();
      lrclib.complete(
        searchAnswer([
          searchItem(id: 'r-a', lyrics: inlineLyrics, durationMs: 202000),
        ]),
      );
      await r.settle();
      expect(r.sourceLyrics.callsOf('own'), 1);
    });

    test('opening the gate after a failed, missed or found end', () async {
      r.started = false;
      r.sources = [ownSource(), fakeSource('a')];
      r.runner.answer(
        'a',
        'lyrics.search',
        const RunFailed(RunFailReason.timeout),
      );
      r.sourceLyrics.answerNone('own');
      r.lookups.watch(target);
      await r.settle();
      expect(r.outcomes[jobKey], isA<LookupFailed>());
      r.started = true;
      r.lookups.recheck();
      await r.restartIfIdle(target);
      expect(r.sourceLyrics.callsOf('own'), 1);
      expect(r.outcomes[jobKey], isA<LookupFailed>(), reason: 'a in backoff');
    });
  });
}
