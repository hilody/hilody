import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/domain/online/online_search_state.dart';
import 'package:hilody/src/lyrics/state/online/online_lookup_providers.dart';
import 'package:hilody/src/lyrics/state/online/online_search_provider.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/domain/sources/sources_at_once.dart';

import '../support/fake_plugin_runner.dart';
import '../support/lyrics_harness.dart';
import '../support/online_lookup_rig.dart' show inlineLyrics;

RunScriptError _limited(Duration? retryAfter) => RunScriptError(
  RunErrorKind.rateLimited,
  'slow down',
  retryAfter: retryAfter,
);

/// The harness clock, [span] later, as the app reads it.
DateTime _after(LyricsHarness h, Duration span) =>
    DateTime.fromMillisecondsSinceEpoch(
      h.clock.add(span).millisecondsSinceEpoch,
    );

void main() {
  late LyricsHarness h;
  late TrackId track;

  Future<void> start({int? slots}) async {
    h = LyricsHarness(runnerSlots: slots);
    track = await h.addSongRow('a.flac');
  }

  tearDown(() => h.dispose());

  ProviderSubscription<OnlineSearchState> listen() =>
      h.container.listen(onlineSearchProvider(track), (_, _) {});

  OnlineSearchNotifier notifier() =>
      h.container.read(onlineSearchProvider(track).notifier);

  test('12 sources, asked 3 at a time: none fails for queue time', () async {
    await start(slots: 4);
    final ids = [for (var i = 0; i < 12; i++) await h.installLyrics('s$i')];
    for (final id in ids) {
      h.runner.on(id, 'lyrics.search', (_, _) async {
        // reuse-ok: test-real-sleep: simulated-latency: the fake plugin answers a search after 5 ms
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return searchAnswer([searchItem(id: id, lyrics: inlineLyrics)]);
      });
    }
    final sub = listen();
    await notifier().search('artist song');
    final state = sub.read();
    expect(state.bySource.keys.toList(), ids);
    expect(state.bySource.values.map((s) => s.phase).toSet(), {
      SourceSearchPhase.results,
    });
    expect(h.runner.maxInFlight, sourcesAtOnce);
    expect(h.runner.calls, hasLength(12));
    expect(
      h.runner.calls.every((c) => (c.input! as Map).keys.single == 'text'),
      isTrue,
    );
  });

  /// Installs [count] sources whose searches end only when the test says so,
  /// whatever is cancelled.
  Future<(List<String>, List<Completer<RunOutcome>>)> held(int count) async {
    final ids = [for (var i = 0; i < count; i++) await h.installLyrics('s$i')];
    final runs = [for (var i = 0; i < count; i++) Completer<RunOutcome>()];
    for (var i = 0; i < count; i++) {
      h.runner.on(ids[i], 'lyrics.search', (_, _) => runs[i].future);
    }
    return (ids, runs);
  }

  List<String> asked() => [for (final c in h.runner.calls) c.installId];

  Future<void> settle() async {
    for (var i = 0; i < 5; i++) {
      await pumpEventQueue();
    }
  }

  test('three run in list order, the next one when one ends', () async {
    await start();
    final (ids, runs) = await held(5);
    final sub = listen();
    final done = notifier().search('x');
    await h.until(() => h.runner.calls.length >= 3);
    await settle();
    expect(asked(), ids.sublist(0, 3));
    runs[1].complete(searchAnswer([]));
    await h.until(() => h.runner.calls.length >= 4);
    await settle();
    expect(asked(), ids.sublist(0, 4));
    expect(sub.read().bySource[ids[1]]!.phase, SourceSearchPhase.empty);
    for (final i in [0, 2, 3, 4]) {
      runs[i].complete(searchAnswer([]));
    }
    await done;
    expect(asked(), ids);
  });

  test('a failed or throwing source gives its slot on', () async {
    await start();
    final (ids, runs) = await held(5);
    final sub = listen();
    final done = expectLater(notifier().search('x'), throwsStateError);
    await h.until(() => h.runner.calls.length == 3);
    runs[0].complete(const RunFailed(RunFailReason.timeout));
    await h.until(() => h.runner.calls.length == 4);
    runs[1].completeError(StateError('boom'));
    await h.until(() => h.runner.calls.length == 5);
    for (final i in [2, 3, 4]) {
      runs[i].complete(searchAnswer([]));
    }
    await done;
    expect(sub.read().bySource[ids[0]]!.phase, SourceSearchPhase.failed);
    expect(sub.read().bySource[ids[4]]!.phase, SourceSearchPhase.empty);
  });

  test('a new search starts while the cancelled runs still hold on; the queued '
      'ones never run', () async {
    await start();
    h.runner.ignoresCancel = true;
    final (ids, runs) = await held(5);
    final sub = listen();
    final first = notifier().search('one');
    await h.until(() => h.runner.calls.length == 3);
    final second = notifier().search('two');
    await h.until(() => h.runner.calls.length >= 6);
    await settle();
    expect(asked().sublist(3), ids.sublist(0, 3));
    for (final run in runs) {
      run.complete(searchAnswer([]));
    }
    await Future.wait([first, second]);
    expect(
      [for (final c in h.runner.calls) (c.input! as Map)['text']],
      [...List.filled(3, 'one'), ...List.filled(5, 'two')],
    );
    expect(sub.read().bySource.values.map((s) => s.phase).toSet(), {
      SourceSearchPhase.empty,
    });
  });

  test('a first search that throws leaves no source waiting', () async {
    await start();
    final p = await h.installLyrics('p');
    h.runner.on(p, 'lyrics.search', (_, _) => throw StateError('boom'));
    final sub = listen();
    await expectLater(notifier().search('x'), throwsStateError);
    expect(sub.read().bySource[p]!.phase, SourceSearchPhase.failed);
    expect(
      sub.read().bySource.values.map((s) => s.phase),
      isNot(contains(SourceSearchPhase.loading)),
    );
  });

  test(
    'per source state: results, empty, failed, needs config, paused',
    () async {
      await start();
      final ok = await h.installLyrics('ok');
      final none = await h.installLyrics('none');
      final bad = await h.installLyrics('bad');
      final cfg = await h.installLyrics('cfg');
      final pause = await h.installLyrics('pause');
      h.runner.answer(
        ok,
        'lyrics.search',
        searchAnswer([searchItem(lyrics: inlineLyrics)]),
      );
      h.runner.answer(none, 'lyrics.search', searchAnswer([]));
      h.runner.answer(
        bad,
        'lyrics.search',
        const RunFailed(RunFailReason.timeout),
      );
      h.runner.answer(cfg, 'lyrics.search', const RunNeedsConfig(['Key']));
      h.runner.answer(pause, 'lyrics.search', RunPaused(DateTime.utc(2027)));
      final sub = listen();
      await notifier().search('x');
      final s = sub.read().bySource;
      expect(s[ok]!.phase, SourceSearchPhase.results);
      expect(s[none]!.phase, SourceSearchPhase.empty);
      expect(s[bad]!.phase, SourceSearchPhase.failed);
      expect(s[bad]!.failure, SourceSearchFailure.network);
      expect(s[cfg]!.phase, SourceSearchPhase.needsConfig);
      expect(s[pause]!.phase, SourceSearchPhase.paused);
      expect(s[pause]!.until, DateTime.utc(2027));
    },
  );

  test('a rate limit pauses the source until the time it gives', () async {
    await start();
    final timed = await h.installLyrics('timed');
    final untimed = await h.installLyrics('untimed');
    final quota = await h.installLyrics('quota');
    h.runner.answer(
      timed,
      'lyrics.search',
      _limited(const Duration(seconds: 30)),
    );
    h.runner.answer(untimed, 'lyrics.search', _limited(null));
    h.runner.answer(
      quota,
      'lyrics.search',
      const RunScriptError(
        RunErrorKind.quota,
        'used up',
        retryAfter: Duration(seconds: 30),
      ),
    );
    final sub = listen();
    await notifier().search('x');
    final s = sub.read().bySource;
    expect(s[timed]!.phase, SourceSearchPhase.paused);
    expect(s[timed]!.until, _after(h, const Duration(seconds: 30)));
    expect(s[untimed]!.phase, SourceSearchPhase.paused);
    expect(s[untimed]!.until, _after(h, const Duration(seconds: 60)));
    expect(s[quota]!.phase, SourceSearchPhase.failed);
    expect(s[quota]!.failure, SourceSearchFailure.server);
    expect(s[quota]!.until, isNull);
  });

  const down = RunFailed(RunFailReason.timeout);

  /// Sources 'bad' and 'ok', searched once for "one": 'bad' fails.
  Future<(String, String, ProviderSubscription<OnlineSearchState>)>
  oneFailed() async {
    await start();
    final bad = await h.installLyrics('bad');
    final ok = await h.installLyrics('ok');
    h.runner.answer(bad, 'lyrics.search', down);
    h.runner.answer(
      ok,
      'lyrics.search',
      searchAnswer([searchItem(lyrics: inlineLyrics)]),
    );
    final sub = listen();
    await notifier().search('one');
    return (bad, ok, sub);
  }

  SourceSearch partOf(ProviderSubscription<OnlineSearchState> sub, String id) =>
      sub.read().bySource[id]!;

  test('a retry asks only that source, for the words searched', () async {
    final (bad, ok, sub) = await oneFailed();
    h.runner.answer(
      bad,
      'lyrics.search',
      searchAnswer([searchItem(id: 'back', lyrics: inlineLyrics)]),
    );
    final before = partOf(sub, ok);
    await notifier().retry(bad);
    expect(h.runner.callsOf(ok), 1);
    expect(h.runner.callsOf(bad), 2);
    expect((h.runner.calls.last.input! as Map)['text'], 'one');
    expect(partOf(sub, bad).matches.single.candidate.remoteId, 'back');
    expect(partOf(sub, bad).retrying, isFalse);
    expect(identical(partOf(sub, ok), before), isTrue);
    // A source that answered is not asked again.
    await notifier().retry(ok);
    expect(h.runner.callsOf(ok), 1);
  });

  test('a source being retried keeps how it stood and runs once', () async {
    final (bad, _, sub) = await oneFailed();
    final answer = Completer<RunOutcome>();
    h.runner.on(bad, 'lyrics.search', (_, _) => answer.future);
    final first = notifier().retry(bad);
    final second = notifier().retry(bad);
    await h.until(() => h.runner.callsOf(bad) == 2);
    await settle();
    expect(partOf(sub, bad).retrying, isTrue);
    expect(partOf(sub, bad).phase, SourceSearchPhase.failed);
    expect(h.runner.callsOf(bad), 2);
    answer.complete(searchAnswer([]));
    await Future.wait([first, second]);
    expect(partOf(sub, bad).phase, SourceSearchPhase.empty);
  });

  test('a new search drops the late answer of a retry', () async {
    final (bad, _, sub) = await oneFailed();
    h.runner.ignoresCancel = true;
    final answer = Completer<RunOutcome>();
    h.runner.on(
      bad,
      'lyrics.search',
      (r, _) =>
          (r.input! as Map)['text'] == 'one' ? answer.future : searchAnswer([]),
    );
    final retried = notifier().retry(bad);
    await h.until(() => h.runner.callsOf(bad) == 2);
    await notifier().search('two');
    answer.complete(
      searchAnswer([searchItem(id: 'old', lyrics: inlineLyrics)]),
    );
    await retried;
    expect(sub.read().text, 'two');
    expect(partOf(sub, bad).phase, SourceSearchPhase.empty);
  });

  test('no retry while a newer search has not shown yet', () async {
    final (bad, _, _) = await oneFailed();
    final next = notifier().search('two');
    final retried = notifier().retry(bad);
    await Future.wait([next, retried]);
    expect(
      [
        for (final c in h.runner.calls)
          if (c.installId == bad) (c.input! as Map)['text'],
      ],
      ['one', 'two'],
    );
  });

  test('retries wait for a place when three are running', () async {
    await start();
    final ids = [for (var i = 0; i < 5; i++) await h.installLyrics('s$i')];
    for (final id in ids) {
      h.runner.answer(id, 'lyrics.search', down);
    }
    listen();
    await notifier().search('x');
    final answers = <Completer<RunOutcome>>[];
    for (final id in ids) {
      h.runner.on(id, 'lyrics.search', (_, _) {
        answers.add(Completer<RunOutcome>());
        return answers.last.future;
      });
    }
    final retries = [for (final id in ids) notifier().retry(id)];
    await h.until(() => answers.length == 3);
    await settle();
    expect(answers, hasLength(3));
    for (var i = 0; i < 5; i++) {
      await h.until(() => answers.length > i);
      answers[i].complete(searchAnswer([]));
    }
    await Future.wait(retries);
    expect(h.runner.maxInFlight, sourcesAtOnce);
  });

  test('a paused source is retried only after its time', () async {
    await start();
    final p = await h.installLyrics('p');
    h.runner.answer(p, 'lyrics.search', _limited(const Duration(seconds: 30)));
    final sub = listen();
    await notifier().search('x');
    h.runner.answer(p, 'lyrics.search', searchAnswer([]));
    await notifier().retry(p);
    expect(h.runner.callsOf(p), 1);
    h.clock = h.clock.add(const Duration(seconds: 31));
    await notifier().retry(p);
    expect(h.runner.callsOf(p), 2);
    expect(partOf(sub, p).phase, SourceSearchPhase.empty);
  });

  test('a retry that throws leaves the source failed', () async {
    final (bad, _, sub) = await oneFailed();
    h.runner.on(bad, 'lyrics.search', (_, _) => throw StateError('boom'));
    await notifier().retry(bad);
    expect(partOf(sub, bad).retrying, isFalse);
    expect(partOf(sub, bad).phase, SourceSearchPhase.failed);
    expect(partOf(sub, bad).failure, SourceSearchFailure.server);
  });

  test('results are ranked with the difference against the song', () async {
    await start();
    final p = await h.installLyrics('p');
    h.runner.answer(
      p,
      'lyrics.search',
      searchAnswer([
        searchItem(id: '1', durationMs: 230000, lyrics: '[00:01.00] a'),
        searchItem(id: '2', durationMs: 201000, lyrics: '[00:01.00] b'),
        searchItem(id: '3', durationMs: 201000, lyrics: 'plain only'),
      ]),
    );
    final sub = listen();
    await notifier().search('x');
    final matches = sub.read().bySource[p]!.matches;
    expect([for (final m in matches) m.candidate.remoteId], ['2', '1', '3']);
    expect(matches.first.delta, const Duration(seconds: 1));
  });

  test(
    'a newer search cancels the older and its answers are dropped',
    () async {
      await start();
      final slow = await h.installLyrics('slow');
      var round = 0;
      h.runner.on(slow, 'lyrics.search', (r, cancel) {
        round++;
        if (round == 1) return Completer<RunOutcome>().future;
        return searchAnswer([searchItem(id: 'new', lyrics: inlineLyrics)]);
      });
      final sub = listen();
      final first = notifier().search('one');
      await h.until(() => h.runner.calls.length == 1);
      await notifier().search('two');
      await first;
      expect(h.runner.cancelled, hasLength(1));
      final state = sub.read();
      expect(state.text, 'two');
      expect(state.bySource[slow]!.matches.single.candidate.remoteId, 'new');
    },
  );

  test('a source installed from a file is asked, whatever an old setting '
      'switched off', () async {
    await start();
    final repo = await h.installLyrics('repo');
    final file = await h.installLyrics('file', fromRepo: false);
    await h.container.read(settingsStoreProvider).write(
      'lyrics.online_sources',
      [
        {'id': file, 'on': false},
      ],
    );
    h.runner.answer(repo, 'lyrics.search', searchAnswer([]));
    h.runner.answer(file, 'lyrics.search', searchAnswer([]));
    final sub = listen();
    await notifier().search('x');
    expect(h.runner.callsOf(file), 1);
    expect(sub.read().bySource.keys, [repo, file]);
  });

  test('a result without lyrics is fetched; one with its own is not', () async {
    await start();
    final p = await h.installLyrics('p');
    h.runner.answer(
      p,
      'lyrics.search',
      searchAnswer([
        searchItem(id: 'own', lyrics: inlineLyrics),
        searchItem(id: 'two-step'),
      ]),
    );
    h.runner.answer(p, 'lyrics.get', lyricsAnswer(plain: 'fetched'));
    final sub = listen();
    await notifier().search('x');
    final matches = sub.read().bySource[p]!.matches;
    final own = matches.firstWhere((m) => m.candidate.remoteId == 'own');
    final twoStep = matches.firstWhere(
      (m) => m.candidate.remoteId == 'two-step',
    );
    expect(
      (await notifier().fetchLyrics(own.candidate))!.syncedLrc,
      inlineLyrics,
    );
    expect(h.runner.callsOf(p, 'lyrics.get'), 0);
    final body = await notifier().fetchLyrics(twoStep.candidate);
    expect(body!.plain, 'fetched');
    expect(h.runner.callsOf(p, 'lyrics.get'), 1);
    expect(sub.read().bodyFetches, isEmpty);
    expect(
      sub
          .read()
          .bySource[p]!
          .matches
          .firstWhere((m) => m.candidate.remoteId == 'two-step')
          .candidate
          .hasBody,
      isTrue,
    );
  });

  test('a failed or empty fetch shows in the state', () async {
    await start();
    final p = await h.installLyrics('p');
    h.runner.answer(p, 'lyrics.search', searchAnswer([searchItem(id: 'a')]));
    h.runner.answer(p, 'lyrics.get', const RunFailed(RunFailReason.timeout));
    final sub = listen();
    await notifier().search('x');
    final cand = sub.read().bySource[p]!.matches.single.candidate;
    expect(await notifier().fetchLyrics(cand), isNull);
    expect(sub.read().bodyFetches[cand.ref]!.phase, BodyFetchPhase.failed);
    h.runner.answer(p, 'lyrics.get', const RunOk('null'));
    expect(await notifier().fetchLyrics(cand), isNull);
    expect(sub.read().bodyFetches[cand.ref]!.phase, BodyFetchPhase.missing);
  });

  test('a search lifts the failure backoff of the sources', () async {
    await start();
    final p = await h.installLyrics('p');
    h.runner.answer(p, 'lyrics.search', searchAnswer([]));
    final sub = listen();
    final backoff = h.container.read(onlineBackoffProvider);
    backoff.failed(p, network: true);
    expect(backoff.of(p), isNotNull);
    await notifier().search('x');
    expect(backoff.of(p), isNull);
    sub.close();
  });

  test('a blank text searches nothing', () async {
    await start();
    final p = await h.installLyrics('p');
    final sub = listen();
    await notifier().search('   ');
    expect(h.runner.calls, isEmpty);
    expect(sub.read().bySource, isEmpty);
    expect(p, isNotEmpty);
  });

  test('two asks for one result share one fetch', () async {
    await start();
    final p = await h.installLyrics('p');
    h.runner.answer(p, 'lyrics.search', searchAnswer([searchItem(id: 'a')]));
    h.runner.on(p, 'lyrics.get', (_, _) async {
      // reuse-ok: test-real-sleep: simulated-latency: the fake plugin answers a lyrics fetch after 10 ms
      await Future<void>.delayed(const Duration(milliseconds: 10));
      return lyricsAnswer(plain: 'fetched');
    });
    final sub = listen();
    await notifier().search('x');
    final cand = sub.read().bySource[p]!.matches.single.candidate;
    final both = await Future.wait([
      notifier().fetchLyrics(cand),
      notifier().fetchLyrics(cand),
    ]);
    expect(both.map((b) => b?.plain), ['fetched', 'fetched']);
    expect(h.runner.callsOf(p, 'lyrics.get'), 1);
  });

  test(
    'a new search does not join the cancelled fetch of the old one',
    () async {
      await start();
      final p = await h.installLyrics('p');
      h.runner.answer(p, 'lyrics.search', searchAnswer([searchItem(id: 'a')]));
      var round = 0;
      h.runner.on(p, 'lyrics.get', (_, _) {
        round++;
        if (round == 1) return Completer<RunOutcome>().future;
        return lyricsAnswer(plain: 'second');
      });
      final sub = listen();
      await notifier().search('x');
      final cand = sub.read().bySource[p]!.matches.single.candidate;
      final old = notifier().fetchLyrics(cand);
      await h.until(() => round == 1);
      await notifier().search('y');
      final fresh = await notifier().fetchLyrics(cand);
      expect(fresh?.plain, 'second');
      expect(await old, isNull);
    },
  );
}
