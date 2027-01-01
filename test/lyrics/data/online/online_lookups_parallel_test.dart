import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/lyrics_status.dart';
import 'package:hilody/src/lyrics/domain/online/lookup_outcome.dart';
import 'package:hilody/src/lyrics/domain/online/playing_run.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../../database/support/test_db.dart';
import '../../support/fake_plugin_runner.dart';
import '../../support/online_lookup_rig.dart';

const _synced = '[00:01.00] words';

/// The questions of one walk go at once; one loop judges and writes them.
void main() {
  late LookupRig r;

  /// The answer each source is waiting for, and the token of that question.
  final gates = <String, Completer<RunOutcome>>{};
  final tokens = <String, RunCancel>{};

  setUp(() async {
    r = LookupRig();
    gates.clear();
    tokens.clear();
    await addTrack(r.db, await addSource(r.db), locator: 'a.flac');
  });
  tearDown(() => r.dispose());

  final target = songTarget(item: ownItem);
  final key = target.cacheKey;
  final jobKey = target.jobKey;

  /// Plugin sources [ids] whose answers the test gives.
  void gated(List<String> ids, {bool own = false}) {
    r.sources = [if (own) ownSource(), for (final id in ids) fakeSource(id)];
    for (final id in ids) {
      r.runner.on(id, 'lyrics.search', (_, cancel) {
        tokens[id] = cancel!;
        return (gates[id] = Completer()).future;
      });
    }
  }

  Future<void> give(String id, RunOutcome outcome) async {
    // Saved results of one rank keep the screen by their age.
    r.clock = r.clock.add(const Duration(seconds: 1));
    gates[id]!.complete(outcome);
    await r.settle();
  }

  RunOk hit(String lyrics, {int? durationMs = 200000}) => searchAnswer([
    searchItem(id: 'r', lyrics: lyrics, durationMs: durationMs),
  ]);

  final miss = searchAnswer([]);

  Future<List<String>> saved() async => [
    for (final row in await r.cache.readFresh(key, now: r.nowMs))
      row.providerId,
  ]..sort();

  Future<String?> shown() async => switch ((await r.resolve(target)).state) {
    LyricsShown(:final lyrics) => lyrics.online!.providerId,
    _ => null,
  };

  List<String> asked() => [for (final c in r.runner.calls) c.installId];

  test('three questions go at once, the next as one returns; five misses '
      'ask each source once', () async {
    gated(['a', 'b', 'c', 'd', 'e']);
    r.lookups.watch(target);
    await r.settle();
    expect(asked(), ['a', 'b', 'c']);
    await give('b', miss);
    expect(asked(), ['a', 'b', 'c', 'd']);
    for (final id in ['a', 'c', 'd', 'e']) {
      await give(id, miss);
    }
    expect(asked(), ['a', 'b', 'c', 'd', 'e']);
    expect(r.runner.maxInFlight, 3);
    expect(await saved(), ['a', 'b', 'c', 'd', 'e']);
    expect(r.lookups.runningJobs, 0);
  });

  test('synced lyrics of this recording cancel the others: no row, no rest, '
      'no fourth question, late answers count for nothing', () async {
    r.runner.ignoresCancel = true;
    gated(['a', 'b', 'c', 'd']);
    r.lookups.watch(target);
    await r.settle();
    await give('c', hit(_synced));
    expect(tokens['a']!.isCancelled, isTrue);
    expect(tokens['b']!.isCancelled, isTrue);
    expect(asked(), ['a', 'b', 'c']);
    expect(r.lookups.runningJobs, 0);
    await give('a', hit('[00:01.00] late'));
    await give('b', const RunFailed(RunFailReason.timeout));
    expect(await saved(), ['c']);
    expect(r.backoff.of('b'), isNull);
    expect(r.outcomes, isEmpty);
  });

  test('plain lyrics, then another length, then this recording: each shows at '
      'once, the others go on, the same rank swaps nothing', () async {
    gated(['a', 'b', 'c', 'd']);
    r.lookups.watch(target);
    await r.settle();
    await give('b', hit('words'));
    expect(await shown(), 'b');
    expect(tokens['a']!.isCancelled || tokens['c']!.isCancelled, isFalse);
    await give('c', hit(_synced, durationMs: 202000));
    expect(await shown(), 'c');
    await give('a', hit(_synced, durationMs: 202000));
    expect(await shown(), 'c');
    expect(tokens['d']!.isCancelled, isFalse);
    await give('d', hit(_synced));
    expect(await shown(), 'd');
    expect(r.lookups.runningJobs, 0);
  });

  test('skipped sources are asked once a walk', () async {
    r.sources = [
      for (final id in ['a', 'b', 'c', 'd']) fakeSource(id),
    ];
    r.runner.answer('a', 'lyrics.search', const RunNeedsConfig(['Key']));
    r.runner.answer(
      'b',
      'lyrics.search',
      RunPaused(r.clock.add(const Duration(minutes: 3))),
    );
    r.runner.answer('c', 'lyrics.search', const RunBusy());
    r.runner.answer('d', 'lyrics.search', miss);
    r.lookups.watch(target);
    await r.settle();
    expect(asked(), ['a', 'b', 'c', 'd']);
    expect(r.lookups.runningJobs, 0);
    expect(r.outcomes[jobKey], isNotNull);
  });

  test('a source that throws fails alone', () async {
    gated(['a', 'b', 'c']);
    r.runner.on('a', 'lyrics.search', (_, _) => throw StateError('boom'));
    r.lookups.watch(target);
    await r.settle();
    await give('b', hit('words'));
    await give('c', miss);
    expect(await saved(), ['b', 'c']);
    expect(r.backoff.of('a'), isNotNull);
    expect(r.lookups.runningJobs, 0);
  });

  test('a cancelled run that is slow to return does not hold up the search '
      'after a refusal', () async {
    r.runner.ignoresCancel = true;
    gated(['a', 'b']);
    r.lookups.watch(target);
    await r.settle();
    await give('a', hit(_synced));
    await r.rejects.add(
      const TrackId(1),
      providerId: 'a',
      remoteId: 'r',
      now: r.nowMs,
    );
    await r.cache.deleteRow(key, 'a');
    r.lookups.recheck();
    await r.restartIfIdle(target);
    expect(r.runner.callsOf('a'), 2);
    expect(r.runner.callsOf('b'), 2);
  });

  test('released with runs that do not stop: their answers write nothing and '
      'no run of the own source stays marked', () async {
    r.runner.ignoresCancel = true;
    r.sourceLyrics.ignoresCancel = true;
    final own = r.sourceLyrics.block('own');
    gated(['a', 'b'], own: true);
    final watch = r.lookups.watch(target);
    await r.settle();
    watch.release();
    await r.settle();
    expect(r.sourceLyrics.tokens.single!.isCancelled, isTrue);
    own.complete(lyricsAnswer(synced: _synced));
    await give('a', hit(_synced));
    await give('b', miss);
    expect(await saved(), isEmpty);
    expect(await r.cache.readFresh(ownItem.cacheKey, now: r.nowMs), isEmpty);
    expect(r.ownRuns.isRunning(ownItem.cacheKey), isFalse);
    expect(r.outcomes, isEmpty);
  });

  test('an answer of the own source dropped before it is written leaves no '
      'run marked', () async {
    final own = r.sourceLyrics.block('own');
    gated(['a'], own: true);
    r.lookups.watch(target);
    await r.settle();
    expect(r.ownRuns.isRunning(ownItem.cacheKey), isTrue);
    // Both return before the walk writes the first.
    gates['a']!.complete(hit(_synced));
    own.complete(lyricsAnswer(synced: _synced));
    await r.settle();
    expect(await saved(), ['a']);
    expect(r.ownRuns.isRunning(ownItem.cacheKey), isFalse);
    expect(r.lookups.runningJobs, 0);
  });

  test('reset under the walk: only the new questions count', () async {
    r.runner.ignoresCancel = true;
    gated(['a']);
    r.lookups.watch(target);
    await r.settle();
    final old = gates['a']!;
    r.lookups.reset();
    await r.settle();
    expect(r.runner.callsOf('a'), 2);
    old.complete(hit(_synced));
    await r.settle();
    expect(await saved(), isEmpty);
    await give('a', miss);
    expect(await saved(), ['a']);
  });

  test('a database error cancels the other questions and leaves no run of the '
      'own source', () async {
    r.sourceLyrics.block('own');
    gated(['a', 'b'], own: true);
    await r.db.customStatement(
      'CREATE TRIGGER fail_write BEFORE INSERT ON online_lyrics '
      "BEGIN SELECT RAISE(ABORT, 'disk full'); END",
    );
    r.lookups.watch(target);
    await r.settle();
    await give('a', miss);
    expect(tokens['b']!.isCancelled, isTrue);
    expect(r.sourceLyrics.cancelled, 1);
    expect(r.ownRuns.isRunning(ownItem.cacheKey), isFalse);
    expect(r.outcomes[jobKey], isA<LookupFailed>());
    expect(r.lookups.runningJobs, 0);
  });

  test('while a tapped run of the own source goes three others run; its '
      'failure is not asked again', () async {
    final tap = r.ownRuns.begin(ownItem.cacheKey);
    gated(['a', 'b', 'c', 'd'], own: true);
    r.lookups.watch(target);
    await r.settle();
    expect(asked(), ['a', 'b', 'c']);
    expect(r.lookups.waitingForTaps, 1);
    r.ownRuns.failed(tap, PlayingRunFailure.network, ownSource());
    await r.settle();
    expect(r.lookups.waitingForTaps, 0);
    for (final id in ['a', 'b', 'c', 'd']) {
      await give(id, miss);
    }
    expect(r.sourceLyrics.calls, isEmpty);
    expect(r.lookups.runningJobs, 0);
  });

  test('playback begins while a source is asked: the own source joins it, '
      'before it returns', () async {
    r.started = false;
    r.sourceLyrics.block('own');
    gated(['a'], own: true);
    r.lookups.watch(target);
    await r.settle();
    expect(r.sourceLyrics.calls, isEmpty);
    r.started = true;
    r.lookups.recheckOwnSources();
    await r.settle();
    expect(r.sourceLyrics.calls, hasLength(1));
    expect(gates['a']!.isCompleted, isFalse);
  });

  test('a failure of a question asked over an empty screen does not count '
      'towards a rest', () async {
    gated(['a', 'b']);
    for (var i = 0; i < 3; i++) {
      final watch = r.lookups.watch(target);
      await r.settle();
      // The plain lyrics land first: the screen is not empty any more when
      // the failure of the other question is written.
      await give('b', hit('words'));
      await give('a', const RunFailed(RunFailReason.timeout));
      watch.release();
      await r.settle();
      await r.cache.deleteRow(key, 'b');
      r.clock = r.clock.add(const Duration(minutes: 5));
    }
    expect(r.runner.callsOf('a'), 3);
    expect(r.backoff.restingOf(jobKey), isEmpty);
  });
}
