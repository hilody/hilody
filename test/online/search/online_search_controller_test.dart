import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/search/online_search_controller.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../lyrics/support/fake_plugin_runner.dart';
import 'search_test_support.dart';

class _CrashingClient extends StreamingRunClient {
  _CrashingClient(super.runner);

  @override
  Future<OnlineResult<PageRead>> search(
    String installId,
    String query, {
    String? next,
    String? filter,
    RunCancel? cancel,
    AiRunOptions? aiOptions,
    bool pausesOnRateLimit = true,
  }) async => throw StateError('Shape of You');
}

const _q = (installId: install, query: 'Blinding Lights');

void main() {
  late FakePluginRunner runner;
  late ProviderContainer c;

  setUp(() {
    runner = FakePluginRunner();
    c = containerOver(runner);
  });

  OnlineSearchView view([SearchKey key = _q]) =>
      c.read(onlineSourceSearchProvider(key));

  ProviderSubscription<OnlineSearchView> open([SearchKey key = _q]) =>
      c.listen(onlineSourceSearchProvider(key), (_, _) {});

  T as<T>(OnlineSearchView v) => v as T;

  group('first page', () {
    test('results', () async {
      runner.answer(
        install,
        'music.search',
        pageJson(top: songs([0]), list: songs(range(1, 4)), next: 'n'),
      );
      open();
      expect(view(), isA<SearchLoading>());
      await settle();
      final r = as<SearchResults>(view());
      expect(r.sections.length, 2);
      expect(r.next, 'n');
      expect(r.paging, isA<PagingIdle>());
    });

    test('empty', () async {
      runner.answer(install, 'music.search', pageJson());
      open();
      await settle();
      expect(view(), isA<SearchEmpty>());
    });

    test('every failure kind ends in SearchFailed with that kind', () async {
      final cases = <OnlineFailureKind, RunOutcome>{
        OnlineFailureKind.server: const RunScriptError(
          RunErrorKind.server,
          'm',
        ),
        OnlineFailureKind.network: const RunScriptError(
          RunErrorKind.network,
          'm',
          fetchFailure: FetchFailureInfo(kind: FetchFailureKind.network),
        ),
        OnlineFailureKind.timeout: const RunFailed(RunFailReason.timeout),
        OnlineFailureKind.rateLimited: const RunScriptError(
          RunErrorKind.rateLimited,
          'm',
        ),
        OnlineFailureKind.needsConfig: const RunNeedsConfig(['Key']),
        OnlineFailureKind.authFailed: const RunScriptError(
          RunErrorKind.auth,
          'm',
        ),
        OnlineFailureKind.invalidOutput: const RunOk('not json'),
        OnlineFailureKind.pluginMissing: const RunUnavailable(
          RunUnavailableReason.notInstalled,
        ),
        OnlineFailureKind.busy: const RunBusy(),
      };
      for (final e in cases.entries) {
        final r = FakePluginRunner()..answer(install, 'music.search', e.value);
        final cc = containerOver(r);
        cc.listen(onlineSourceSearchProvider(_q), (_, _) {});
        await settle();
        final v = cc.read(onlineSourceSearchProvider(_q));
        expect(v, isA<SearchFailed>(), reason: '${e.key}');
        expect((v as SearchFailed).failure.kind, e.key);
      }
    });

    test(
      'a thrown error becomes an internal failure; its text is not logged',
      () async {
        final logs = captureLogs();
        final crashing = containerOver(runner, client: _CrashingClient(runner));
        crashing.listen(onlineSourceSearchProvider(_q), (_, _) {});
        await settle();
        final v = crashing.read(onlineSourceSearchProvider(_q)) as SearchFailed;
        expect(v.failure.kind, OnlineFailureKind.internal);
        expect(flat(logs), contains('StateError'));
        expect(flat(logs), isNot(contains('Shape of You')));
        expect(flat(logs), isNot(contains('Blinding Lights')));
      },
    );

    test('retryAt of a rate limit is stored once and does not move', () async {
      runner.answer(
        install,
        'music.search',
        const RunScriptError(
          RunErrorKind.rateLimited,
          'm',
          retryAfter: Duration(seconds: 30),
        ),
      );
      final sub = open();
      await settle();
      final first = as<SearchFailed>(view()).retryAt;
      expect(first, isNotNull);
      sub.pause();
      await settle();
      sub.resume();
      await settle();
      expect(runner.callsOf(install, 'music.search'), 1);
      // reuse-ok: test-real-sleep: negative-wait: no retry may have been scheduled; the retryAt check follows
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(as<SearchFailed>(view()).retryAt, first);
    });

    test('retry waits for a known retryAt', () async {
      runner.answer(
        install,
        'music.search',
        const RunScriptError(
          RunErrorKind.rateLimited,
          'm',
          retryAfter: Duration(minutes: 5),
        ),
      );
      open();
      await settle();
      c.read(onlineSourceSearchProvider(_q).notifier).retry();
      await settle();
      expect(runner.callsOf(install, 'music.search'), 1);
      expect(view(), isA<SearchFailed>());
    });

    test(
      'retry after a failed first page loads again with a new run',
      () async {
        final tokens = <RunCancel?>[];
        var n = 0;
        runner.on(install, 'music.search', (_, cancel) {
          tokens.add(cancel);
          return n++ == 0
              ? const RunScriptError(RunErrorKind.server, 'm')
              : pageJson(list: songs([1]));
        });
        open();
        await settle();
        expect(view(), isA<SearchFailed>());
        c.read(onlineSourceSearchProvider(_q).notifier).retry();
        expect(view(), isA<SearchLoading>());
        await settle();
        expect(view(), isA<SearchResults>());
        expect(tokens.length, 2);
        // The queue gives each run its own token, unlinked when the run ends;
        // the first run had already failed, so only the new run's token counts.
        expect(tokens.last!.isCancelled, isFalse);
      },
    );

    test('pluginChanged is retried once silently, then fails', () async {
      runner.answerInOrder(install, 'music.search', [
        const RunCancelled(RunCancelReason.pluginChanged),
        pageJson(list: songs([1])),
      ]);
      open();
      await settle();
      expect(view(), isA<SearchResults>());
      expect(runner.callsOf(install, 'music.search'), 2);

      final r2 = FakePluginRunner()
        ..answer(
          install,
          'music.search',
          const RunCancelled(RunCancelReason.pluginChanged),
        );
      final c2 = containerOver(r2);
      c2.listen(onlineSourceSearchProvider(_q), (_, _) {});
      await settle();
      expect(r2.callsOf(install, 'music.search'), 2);
      expect(
        (c2.read(onlineSourceSearchProvider(_q)) as SearchFailed).failure.kind,
        OnlineFailureKind.pluginChanged,
      );
    });

    test(
      'a failed first page can be told to retry when config is ready',
      () async {
        runner.answerInOrder(install, 'music.search', [
          const RunNeedsConfig(['Key']),
          pageJson(list: songs([1])),
        ]);
        open();
        await settle();
        c.read(onlineSourceSearchProvider(_q).notifier).onConfigChanged();
        await settle();
        expect(view(), isA<SearchResults>());
      },
    );

    test('config hooks do nothing for other failures', () async {
      runner.answer(
        install,
        'music.search',
        const RunScriptError(RunErrorKind.server, 'm'),
      );
      open();
      await settle();
      final n = c.read(onlineSourceSearchProvider(_q).notifier);
      n.onConfigChanged();
      n.onConfigChanged();
      await settle();
      expect(runner.callsOf(install, 'music.search'), 1);
    });

    test('config change retries an auth failure', () async {
      runner.answerInOrder(install, 'music.search', [
        const RunScriptError(RunErrorKind.auth, 'm'),
        pageJson(list: songs([1])),
      ]);
      open();
      await settle();
      c.read(onlineSourceSearchProvider(_q).notifier).onConfigChanged();
      await settle();
      expect(view(), isA<SearchResults>());
    });
  });

  group('lifetime', () {
    test('last listener gone while loading: run cancelled, new query not queued behind', () async {
      runner.on(install, 'music.search', (req, _) {
        return (req.input! as Map)['query'] == 'Blinding Lights'
            ? Completer<RunOutcome>().future
            : pageJson(list: songs([1]));
      });
      final sub = open();
      await settle();
      sub.close();
      await settle();
      expect(runner.cancelled.length, 1);
      const other = (installId: install, query: 'Levitating');
      open(other);
      await settle();
      expect(view(other), isA<SearchResults>());
    });

    test('paused then resumed: the interrupted load runs again', () async {
      var n = 0;
      runner.on(install, 'music.search', (_, _) {
        return n++ == 0
            ? Completer<RunOutcome>().future
            : pageJson(list: songs([1]));
      });
      final sub = open();
      await settle();
      sub.pause();
      await settle();
      expect(runner.cancelled.length, 1);
      sub.resume();
      await settle();
      expect(runner.callsOf(install, 'music.search'), 2);
      expect(view(), isA<SearchResults>());
    });

    test(
      'a late answer of a cancelled load never overwrites a newer one',
      () async {
        final first = Completer<RunOutcome>();
        var n = 0;
        runner.on(install, 'music.search', (_, _) {
          return n++ == 0 ? first.future : pageJson(list: songs([7]));
        });
        final sub = open();
        await settle();
        sub.pause();
        await settle();
        sub.resume();
        await settle();
        first.complete(pageJson(list: songs([99])));
        await settle();
        final r = as<SearchResults>(view());
        expect(r.sections.single.cards.single.id, 's7');
      },
    );

    test('resumed then covered again in the same turn starts no run', () async {
      var n = 0;
      runner.on(install, 'music.search', (_, _) {
        return n++ == 0
            ? Completer<RunOutcome>().future
            : pageJson(list: songs([1]));
      });
      final sub = open();
      await settle();
      sub.pause();
      await settle();
      sub.resume();
      sub.pause();
      await settle();
      expect(runner.callsOf(install, 'music.search'), 1);
      sub.resume();
      await settle();
      expect(runner.callsOf(install, 'music.search'), 2);
      expect(view(), isA<SearchResults>());
    });

    test('a failure is not kept: reopening runs again', () async {
      runner.answer(
        install,
        'music.search',
        const RunScriptError(RunErrorKind.server, 'm'),
      );
      final sub = open();
      await settle();
      sub.close();
      await settle();
      open();
      await settle();
      expect(runner.callsOf(install, 'music.search'), 2);
    });

    testWidgets('results stay 5 minutes without a listener, then go', (
      tester,
    ) async {
      final r = FakePluginRunner()
        ..answer(install, 'music.search', pageJson(list: songs([1])));
      final cc = containerOver(r);
      var sub = cc.listen(onlineSourceSearchProvider(_q), (_, _) {});
      await tester.pump();
      sub.close();
      await tester.pump(const Duration(minutes: 4));
      sub = cc.listen(onlineSourceSearchProvider(_q), (_, _) {});
      await tester.pump();
      expect(r.callsOf(install, 'music.search'), 1);
      expect(cc.read(onlineSourceSearchProvider(_q)), isA<SearchResults>());
      sub.close();
      await tester.pump(const Duration(minutes: 4));
      // The timer restarted when the last listener left again.
      cc.listen(onlineSourceSearchProvider(_q), (_, _) {}).close();
      await tester.pump(const Duration(minutes: 5, seconds: 1));
      cc.listen(onlineSourceSearchProvider(_q), (_, _) {});
      await tester.pump();
      expect(r.callsOf(install, 'music.search'), 2);
    });
  });

  testWidgets('no results are kept 5 minutes too', (tester) async {
    final r = FakePluginRunner()..answer(install, 'music.search', pageJson());
    final cc = containerOver(r);
    final sub = cc.listen(onlineSourceSearchProvider(_q), (_, _) {});
    await tester.pump();
    sub.close();
    await tester.pump(const Duration(minutes: 4));
    cc.listen(onlineSourceSearchProvider(_q), (_, _) {});
    await tester.pump();
    expect(r.callsOf(install, 'music.search'), 1);
    expect(cc.read(onlineSourceSearchProvider(_q)), isA<SearchEmpty>());
  });

  testWidgets('a hold dropped while covered is taken back on resume', (
    tester,
  ) async {
    final r = FakePluginRunner()
      ..answer(install, 'music.search', pageJson(list: songs([1])));
    final cc = containerOver(r);
    final sub = cc.listen(onlineSourceSearchProvider(_q), (_, _) {});
    await tester.pump();
    sub.pause();
    await tester.pump(const Duration(minutes: 6));
    sub.resume();
    await tester.pump();
    sub.close();
    await tester.pump(const Duration(minutes: 4));
    cc.listen(onlineSourceSearchProvider(_q), (_, _) {});
    await tester.pump();
    expect(r.callsOf(install, 'music.search'), 1);
  });

  testWidgets('after an invalidate, results are kept 5 minutes again', (
    tester,
  ) async {
    final r = FakePluginRunner()
      ..answer(install, 'music.search', pageJson(list: songs([1])));
    final cc = containerOver(r);
    var sub = cc.listen(onlineSourceSearchProvider(_q), (_, _) {});
    await tester.pump();
    cc.invalidate(onlineSourceSearchProvider(_q));
    cc.read(onlineSourceSearchProvider(_q)); // the rebuild is lazy
    await tester.pump();
    expect(r.callsOf(install, 'music.search'), 2);
    expect(cc.read(onlineSourceSearchProvider(_q)), isA<SearchResults>());
    sub.close();
    await tester.pump(const Duration(minutes: 4));
    sub = cc.listen(onlineSourceSearchProvider(_q), (_, _) {});
    await tester.pump();
    expect(r.callsOf(install, 'music.search'), 2);
    sub.close();
    await tester.pump(const Duration(minutes: 5, seconds: 1));
    cc.listen(onlineSourceSearchProvider(_q), (_, _) {});
    await tester.pump();
    expect(r.callsOf(install, 'music.search'), 3);
  });

  group('paging', () {
    test('loadMore appends, a second call while loading is ignored', () async {
      runner.answerInOrder(install, 'music.search', [
        pageJson(list: songs([1, 2]), next: 'p2'),
        pageJson(list: songs([3, 4]), next: 'p3'),
      ]);
      open();
      await settle();
      final n = c.read(onlineSourceSearchProvider(_q).notifier);
      n.loadMore();
      n.loadMore();
      expect(as<SearchResults>(view()).paging, isA<PagingLoading>());
      await settle();
      final r = as<SearchResults>(view());
      expect(r.sections.single.cards.length, 4);
      expect(r.next, 'p3');
      expect(runner.callsOf(install, 'music.search'), 2);
      expect((runner.calls.last.input! as Map)['next'], 'p2');
    });

    test('loadMore without next does nothing', () async {
      runner.answer(install, 'music.search', pageJson(list: songs([1])));
      open();
      await settle();
      c.read(onlineSourceSearchProvider(_q).notifier).loadMore();
      await settle();
      expect(runner.callsOf(install, 'music.search'), 1);
    });

    test('a failed page keeps the rows; retry loads it again', () async {
      runner.answerInOrder(install, 'music.search', [
        pageJson(list: songs([1, 2]), next: 'p2'),
        const RunScriptError(RunErrorKind.server, 'm'),
        pageJson(list: songs([3]), next: null),
      ]);
      open();
      await settle();
      final n = c.read(onlineSourceSearchProvider(_q).notifier);
      n.loadMore();
      await settle();
      var r = as<SearchResults>(view());
      expect(r.paging, isA<PagingFailed>());
      expect(r.sections.single.cards.length, 2);
      n.retry();
      await settle();
      r = as<SearchResults>(view());
      expect(r.paging, isA<PagingIdle>());
      expect(r.sections.single.cards.length, 3);
    });

    for (final (name, fail, hook) in [
      (
        'auth, config change',
        const RunScriptError(RunErrorKind.auth, 'm'),
        (OnlineSearchController n) => n.onConfigChanged(),
      ),
      (
        'needs config, config ready',
        const RunNeedsConfig(['Key']),
        (OnlineSearchController n) => n.onConfigChanged(),
      ),
    ]) {
      test('a page that failed on a setting loads again: $name', () async {
        runner.answerInOrder(install, 'music.search', [
          pageJson(list: songs([1, 2]), next: 'p2'),
          fail,
          pageJson(list: songs([3]), next: null),
        ]);
        open();
        await settle();
        final n = c.read(onlineSourceSearchProvider(_q).notifier);
        n.loadMore();
        await settle();
        expect(as<SearchResults>(view()).paging, isA<PagingFailed>());
        hook(n);
        await settle();
        final r = as<SearchResults>(view());
        expect(r.paging, isA<PagingIdle>());
        expect(r.sections.single.cards.length, 3);
        expect((runner.calls.last.input! as Map)['next'], 'p2');
      });
    }

    test('the same cards under fresh tokens stop paging', () async {
      var n = 0;
      runner.on(
        install,
        'music.search',
        (_, _) => pageJson(list: songs([1, 2]), next: 'tok${n++}'),
      );
      open();
      await settle();
      final ctl = c.read(onlineSourceSearchProvider(_q).notifier);
      ctl.loadMore();
      await settle();
      final r = as<SearchResults>(view());
      expect(r.next, isNull);
      ctl.loadMore();
      await settle();
      expect(runner.callsOf(install, 'music.search'), 2);
    });

    test(
      'paging interrupted by a covering route reloads the page on resume',
      () async {
        var n = 0;
        runner.on(install, 'music.search', (_, _) {
          n++;
          if (n == 1) return pageJson(list: songs([1]), next: 'p2');
          return n == 2
              ? Completer<RunOutcome>().future
              : pageJson(list: songs([2]));
        });
        final sub = open();
        await settle();
        c.read(onlineSourceSearchProvider(_q).notifier).loadMore();
        await settle();
        sub.pause();
        await settle();
        sub.resume();
        await settle();
        expect(as<SearchResults>(view()).sections.single.cards.length, 2);
      },
    );
  });

  group('one filter', () {
    test('runs the plugin with the filter and flattens the answer', () async {
      runner.answer(
        install,
        'music.search',
        pageJson(top: songs([0]), shelf: songs([1]), next: 'n'),
      );
      c.listen(searchProviderFor(_q, 'videos'), (_, _) {});
      await settle();
      expect((runner.calls.single.input as Map)['filter'], 'videos');
      final r = as<SearchResults>(c.read(searchProviderFor(_q, 'videos')));
      expect(r.oneKind, isTrue);
      expect(r.sections.single.cards.length, 2);
      expect(r.next, 'n');
    });

    test('the unfiltered provider sends no filter', () async {
      runner.answer(install, 'music.search', pageJson(list: songs([0])));
      open();
      await settle();
      expect((runner.calls.single.input as Map).containsKey('filter'), isFalse);
      expect(as<SearchResults>(view()).oneKind, isFalse);
    });

    test('a chip no longer watched is cancelled; its late answer never '
        'reaches the next chip', () async {
      final done = <String, Completer<RunOutcome>>{
        'videos': Completer<RunOutcome>(),
        'playlists': Completer<RunOutcome>(),
      };
      runner.on(
        install,
        'music.search',
        (req, _) => done[(req.input as Map)['filter']]!.future,
      );
      final a = c.listen(searchProviderFor(_q, 'videos'), (_, _) {});
      await settle();
      a.close();
      await settle();
      expect(runner.cancelled.length, 1);
      c.listen(searchProviderFor(_q, 'playlists'), (_, _) {});
      await settle();
      done['videos']!.complete(pageJson(list: songs([1, 2])));
      done['playlists']!.complete(pageJson(list: songs([7])));
      await settle();
      final r = as<SearchResults>(c.read(searchProviderFor(_q, 'playlists')));
      expect([for (final x in r.sections.single.cards) x.id], ['s7']);
    });

    test('each chip has its own state', () async {
      runner.answer(install, 'music.search', pageJson(list: songs([0, 1])));
      open();
      c.listen(searchProviderFor(_q, 'videos'), (_, _) {});
      await settle();
      expect(runner.calls.length, 2);
      expect(
        identical(view(), c.read(searchProviderFor(_q, 'videos'))),
        isFalse,
      );
    });
  });

  test('the query never reaches the log', () async {
    final logs = captureLogs();
    runner.answer(
      install,
      'music.search',
      const RunScriptError(RunErrorKind.server, 'm'),
    );
    open();
    await settle();
    expect(flat(logs), isNot(contains('Blinding')));
  });
}

Iterable<int> range(int a, int b) sync* {
  for (var i = a; i < b; i++) {
    yield i;
  }
}
