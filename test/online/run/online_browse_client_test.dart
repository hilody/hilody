import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/run/install_run_queue.dart';
import 'package:hilody/src/online/data/run/online_browse_client.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/home_answer.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/contract/script_call.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/domain/link/pasted_link.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/domain/run/run_request.dart';

import '../../lyrics/support/fake_plugin_runner.dart';

const id = 'inst';

final scripts = DeclaredScripts(id, {
  for (final k in [
    'search',
    'stream',
    'home',
    'genre',
    'album',
    'playlist',
    'artist',
    'related',
    'resolve',
    'tab',
  ])
    k: '$k.js',
});

RunOk page([int cards = 1]) => RunOk(
  jsonEncode({
    'items': [
      for (var i = 0; i < cards; i++) {'id': '$i', 'title': 'Song $i'},
    ],
  }),
);

RunOk detail() => RunOk(
  jsonEncode({
    'title': 'Album',
    'items': [
      {'id': '1', 'title': 'Song'},
    ],
  }),
);

RunOk genreList() => RunOk(
  jsonEncode([
    {'title': 'Pop', 'input': 'pop'},
  ]),
);

RunOk card() => RunOk(jsonEncode({'id': '1', 'title': 'Song'}));

RunOk lazyOnly() => RunOk(
  jsonEncode({
    'sections': [
      {'title': 'Later', 'script': 'tab', 'input': 'x'},
    ],
  }),
);

OnlineFailure failed<T>(OnlineResult<T> r) => (r as OnlineFailed<T>).failure;

void main() {
  late FakePluginRunner runner;
  late InstallRunQueue queue;
  late Set<String> locked;
  late OnlineBrowseClient client;

  Future<Set<String>> Function() lockedIds = () async => locked;

  setUp(() {
    runner = FakePluginRunner();
    queue = InstallRunQueue();
    locked = {};
    lockedIds = () async => locked;
    client = OnlineBrowseClient(
      runner,
      queue,
      () => lockedIds(),
      run: <R>(f) async => f(),
    );
  });

  group('requests', () {
    test(
      'the user\'s own runs may use the web sign-in, the AI\'s not',
      () async {
        for (final s in ['home', 'tab', 'album', 'playlist', 'artist']) {
          runner.answer(id, s, s == 'home' || s == 'tab' ? page() : detail());
        }
        final cancel = RunCancel();
        const tab = ScriptCall(installId: id, script: 'tab', input: 'in');
        for (final ai in [null, const AiRunOptions()]) {
          await client.home(scripts, cancel: cancel, aiOptions: ai);
          await client.page(scripts, tab, cancel: cancel, aiOptions: ai);
          await client.album(scripts, 'a1', cancel: cancel, aiOptions: ai);
          await client.playlist(scripts, 'p1', cancel: cancel, aiOptions: ai);
          await client.artist(scripts, 'r1', cancel: cancel, aiOptions: ai);
        }
        expect(
          [for (final c in runner.calls) (c.script, c.webSession)],
          [
            for (final mine in [true, false])
              for (final s in ['home', 'tab', 'album', 'playlist', 'artist'])
                (s, mine),
          ],
        );
      },
    );

    test('script, input and the shared settings of every method', () async {
      for (final s in [
        'home',
        'genre',
        'album',
        'playlist',
        'artist',
        'related',
        'resolve',
      ]) {
        runner.answer(id, s, page());
      }
      runner
        ..answer(id, 'genre', genreList())
        ..answer(id, 'album', detail())
        ..answer(id, 'playlist', detail())
        ..answer(id, 'artist', detail())
        ..answer(id, 'resolve', card())
        ..answer(id, 'tab', page());
      final cancel = RunCancel();
      final link = checkPastedLink(id, 'https://example.com/a')!;
      await client.home(scripts, cancel: cancel, aiOptions: null);
      await client.page(
        scripts,
        const ScriptCall(installId: id, script: 'tab', input: 'in'),
        next: 'n1',
        cancel: cancel,
        aiOptions: null,
      );
      await client.lazy(
        scripts,
        const ScriptCall(installId: id, script: 'tab', input: 'lz'),
        cancel: cancel,
        aiOptions: null,
      );
      await client.genres(scripts, cancel: cancel, aiOptions: null);
      await client.album(scripts, 'a1', cancel: cancel, aiOptions: null);
      await client.playlist(
        scripts,
        'p1',
        next: 'n2',
        cancel: cancel,
        aiOptions: null,
      );
      await client.artist(scripts, 'r1', cancel: cancel, aiOptions: null);
      await client.related(
        scripts,
        't1',
        next: 'n3',
        cancel: cancel,
        aiOptions: null,
      );
      await client.resolve(scripts, link, cancel: cancel, aiOptions: null);
      expect(runner.calls.map((c) => c.script), [
        'home',
        'tab',
        'tab',
        'genre',
        'album',
        'playlist',
        'artist',
        'related',
        'resolve',
      ]);
      expect(runner.calls.map((c) => c.input), [
        isEmpty,
        {'input': 'in', 'next': 'n1'},
        {'input': 'lz'},
        isEmpty,
        {'id': 'a1'},
        {'id': 'p1', 'next': 'n2'},
        {'id': 'r1'},
        {'id': 't1', 'next': 'n3'},
        {'url': link.normalized},
      ]);
      for (final c in runner.calls) {
        expect(c.logInput, isFalse, reason: c.script);
        expect(c.timeout, pageRunTimeout);
        expect(c.timeout, const Duration(seconds: 20));
        expect(c.kinds, {PluginKind.streaming});
        expect(c.persistStorage, isTrue);
        expect(c.installId, id);
        // All of them runs of the user.
        expect(c.webSession, isTrue, reason: c.script);
      }
    });

    test('bad arguments throw before any run', () async {
      final cancel = RunCancel();
      const other = ScriptCall(installId: 'x', script: 'tab', input: '');
      final foreign = checkPastedLink('x', 'https://example.com/a')!;
      expect(() {
        client.page(scripts, other, cancel: cancel, aiOptions: null);
      }, throwsArgumentError);
      expect(() {
        client.lazy(scripts, other, cancel: cancel, aiOptions: null);
      }, throwsArgumentError);
      expect(() {
        client.resolve(scripts, foreign, cancel: cancel, aiOptions: null);
      }, throwsArgumentError);
      expect(() {
        client.album(scripts, '', cancel: cancel, aiOptions: null);
      }, throwsArgumentError);
      expect(() {
        client.artist(scripts, 'a' * 5000, cancel: cancel, aiOptions: null);
      }, throwsArgumentError);
      expect(() {
        client.related(scripts, '..', cancel: cancel, aiOptions: null);
      }, throwsArgumentError);
      for (final fixed in ['stream', 'search', 'autocomplete', 'lyrics']) {
        expect(
          () {
            client.page(
              scripts,
              ScriptCall(installId: id, script: fixed, input: ''),
              cancel: cancel,
              aiOptions: null,
            );
          },
          throwsArgumentError,
          reason: fixed,
        );
      }
      await pumpEventQueue();
      expect(runner.calls, isEmpty);
    });
  });

  group('the Free lock', () {
    test('a locked install runs nothing', () async {
      locked = {id};
      final r = await client.home(
        scripts,
        cancel: RunCancel(),
        aiOptions: null,
      );
      expect(failed(r).kind, OnlineFailureKind.noScript);
      expect(runner.calls, isEmpty);
    });

    test('a lock check that throws runs nothing', () async {
      lockedIds = () async => throw StateError('db closed');
      final r = await client.genres(
        scripts,
        cancel: RunCancel(),
        aiOptions: null,
      );
      expect(failed(r).kind, OnlineFailureKind.noScript);
      expect(runner.calls, isEmpty);
    });

    test('locked while waiting in the queue: noScript, no run', () async {
      final searches = StreamingRunClient(runner, queue: queue);
      runner.blockUntilCancelled(id, 'search');
      final running = RunCancel();
      final search = searches.search(id, 'q', cancel: running, aiOptions: null);
      await pumpEventQueue();
      final home = client.home(scripts, cancel: RunCancel(), aiOptions: null);
      await pumpEventQueue();
      locked = {id};
      running.cancel();
      await search;
      expect(failed(await home).kind, OnlineFailureKind.noScript);
      expect(runner.calls.map((c) => c.script), ['search']);
    });

    test('a lock read that throws once the turn comes: noScript', () async {
      final searches = StreamingRunClient(runner, queue: queue);
      runner.blockUntilCancelled(id, 'search');
      final running = RunCancel();
      final search = searches.search(id, 'q', cancel: running, aiOptions: null);
      await pumpEventQueue();
      final home = client.home(scripts, cancel: RunCancel(), aiOptions: null);
      await pumpEventQueue();
      lockedIds = () async => throw StateError('db closed');
      running.cancel();
      await search;
      expect(failed(await home).kind, OnlineFailureKind.noScript);
      expect(runner.calls.map((c) => c.script), ['search']);
    });

    test('another install being locked does not matter', () async {
      locked = {'other'};
      runner.answer(id, 'home', page());
      expect(
        await client.home(scripts, cancel: RunCancel(), aiOptions: null),
        isA<OnlineOk<HomeRead>>(),
      );
    });
  });

  group('the queue', () {
    test('a browse call waits behind a search of the same install', () async {
      final searches = StreamingRunClient(runner, queue: queue);
      runner
        ..blockUntilCancelled(id, 'search')
        ..answer(id, 'home', page());
      final running = RunCancel();
      final search = searches.search(id, 'q', cancel: running, aiOptions: null);
      await pumpEventQueue();
      final home = client.home(scripts, cancel: RunCancel(), aiOptions: null);
      await pumpEventQueue();
      expect(runner.calls.map((c) => c.script), ['search']);
      expect(runner.cancelled, isEmpty);
      running.cancel();
      await search;
      expect(await home, isA<OnlineOk<HomeRead>>());
    });

    test('two installs run at once', () async {
      final other = DeclaredScripts('other', {'home': 'home.js'});
      runner
        ..blockUntilCancelled(id, 'home')
        ..answer('other', 'home', page());
      final running = RunCancel();
      final blocked = client.home(scripts, cancel: running, aiOptions: null);
      await pumpEventQueue();
      expect(
        await client.home(other, cancel: RunCancel(), aiOptions: null),
        isA<OnlineOk<HomeRead>>(),
      );
      running.cancel();
      expect(await blocked, isA<OnlineAbandoned<HomeRead>>());
    });

    test(
      'the current track stream cuts a running home, which runs again',
      () async {
        final streams = StreamingRunClient(runner, queue: queue);
        var n = 0;
        runner
          ..on(
            id,
            'home',
            (_, _) => ++n == 1 ? Completer<RunOutcome>().future : page(),
          )
          ..answer(
            id,
            'stream',
            RunOk(
              jsonEncode({
                'url': 'https://cdn.example.com/a.mp3',
                'mimeType': 'audio/mpeg',
              }),
            ),
          );
        final home = client.home(scripts, cancel: RunCancel(), aiOptions: null);
        await pumpEventQueue();
        await streams.stream(id, 'x');
        expect(await home, isA<OnlineOk<HomeRead>>());
        expect(runner.calls.map((c) => c.script), ['home', 'stream', 'home']);
      },
    );

    test('cancel while queued: abandoned, the runner never sees it', () async {
      runner.blockUntilCancelled(id, 'home');
      final running = RunCancel();
      final first = client.home(scripts, cancel: running, aiOptions: null);
      await pumpEventQueue();
      final queued = RunCancel();
      final second = client.genres(scripts, cancel: queued, aiOptions: null);
      await pumpEventQueue();
      queued.cancel();
      expect(await second, isA<OnlineAbandoned>());
      expect(runner.calls.map((c) => c.script), ['home']);
      running.cancel();
      expect(await first, isA<OnlineAbandoned<HomeRead>>());
    });
  });

  group('failures of a run', () {
    Future<OnlineFailureKind> kindOf(RunOutcome o) async {
      runner.answer(id, 'home', o);
      return failed(
        await client.home(scripts, cancel: RunCancel(), aiOptions: null),
      ).kind;
    }

    test('map to the contract kinds', () async {
      expect(
        await kindOf(const RunUnavailable(RunUnavailableReason.noScript)),
        OnlineFailureKind.noScript,
      );
      expect(await kindOf(RunPaused(DateTime(2030))), OnlineFailureKind.paused);
      expect(await kindOf(const RunBusy()), OnlineFailureKind.busy);
      expect(
        await kindOf(const RunScriptError(RunErrorKind.auth, 'm')),
        OnlineFailureKind.authFailed,
      );
      expect(
        await kindOf(const RunCancelled(RunCancelReason.pluginChanged)),
        OnlineFailureKind.pluginChanged,
      );
    });

    test('a page with only a lazy section is content, not empty', () async {
      runner.answer(
        id,
        'home',
        RunOk(
          lazyOnly().outputJson,
          fetchFailure: const FetchFailureInfo(kind: FetchFailureKind.network),
        ),
      );
      expect(
        await client.home(scripts, cancel: RunCancel(), aiOptions: null),
        isA<OnlineOk<HomeRead>>(),
      );
    });

    test('an empty page with a failure inside is that failure', () async {
      runner.answer(
        id,
        'home',
        RunOk(
          jsonEncode({'items': <Object?>[]}),
          fetchFailure: const FetchFailureInfo(kind: FetchFailureKind.network),
        ),
      );
      expect(
        failed(await client.home(scripts, cancel: RunCancel(), aiOptions: null))
            .kind,
        OnlineFailureKind.network,
      );
    });
  });

  group('a browse answer that cannot be read', () {
    RunOk broken([FetchFailureKind? kind]) => RunOk(
      'not json',
      fetchFailure: kind == null ? null : FetchFailureInfo(kind: kind),
    );

    test('shows the failure inside the run, and reports once', () async {
      runner.answer(id, 'home', broken(FetchFailureKind.network));
      final r = await client.home(
        scripts,
        cancel: RunCancel(),
        aiOptions: null,
      );
      expect(failed(r).kind, OnlineFailureKind.network);
      expect(runner.rejectedOutputs, hasLength(1));
    });

    test('a blocked host shows as blocked, reported', () async {
      runner.answer(id, 'genre', broken(FetchFailureKind.blockedHost));
      final r = await client.genres(
        scripts,
        cancel: RunCancel(),
        aiOptions: null,
      );
      expect(failed(r).kind, OnlineFailureKind.blockedHost);
      expect(runner.rejectedOutputs, hasLength(1));
    });

    test('without a failure inside the run it is invalid output', () async {
      runner.answer(id, 'home', broken());
      final r = await client.home(
        scripts,
        cancel: RunCancel(),
        aiOptions: null,
      );
      expect(failed(r).kind, OnlineFailureKind.invalidOutput);
      expect(runner.rejectedOutputs, hasLength(1));
    });

    test('search and stream keep invalid output', () async {
      final streams = StreamingRunClient(runner);
      runner
        ..answer(id, 'search', broken(FetchFailureKind.network))
        ..answer(id, 'stream', broken(FetchFailureKind.network));
      final search = await streams.search(id, 'q', aiOptions: null);
      final stream = await streams.stream(id, 'x');
      expect(failed(search).kind, OnlineFailureKind.invalidOutput);
      expect(failed(stream).kind, OnlineFailureKind.invalidOutput);
      expect(runner.rejectedOutputs, hasLength(2));
    });
  });

  group('an empty browse answer', () {
    final empty = jsonEncode({'title': 'Album', 'items': <Object?>[]});
    RunOk withFailure(String json) => RunOk(
      json,
      fetchFailure: const FetchFailureInfo(kind: FetchFailureKind.network),
    );

    test('empty home with a failure inside is that failure', () async {
      runner.answer(id, 'home', withFailure(jsonEncode({'items': []})));
      final r = await client.home(
        scripts,
        cancel: RunCancel(),
        aiOptions: null,
      );
      expect(failed(r).kind, OnlineFailureKind.network);
    });

    test('empty detail with a failure inside is that failure', () async {
      runner.answer(id, 'album', withFailure(empty));
      final r = await client.album(
        scripts,
        'a1',
        cancel: RunCancel(),
        aiOptions: null,
      );
      expect(failed(r).kind, OnlineFailureKind.network);
    });

    test('empty detail without one is a valid empty album', () async {
      runner.answer(id, 'album', RunOk(empty));
      final r = await client.album(
        scripts,
        'a1',
        cancel: RunCancel(),
        aiOptions: null,
      );
      expect(r, isA<OnlineOk>());
    });
  });

  group('AiRunOptions on browse', () {
    RunOk streamOk() => RunOk(
      jsonEncode({
        'url': 'https://cdn.example.com/a.mp3',
        'mimeType': 'audio/mpeg',
      }),
    );

    test('yieldsToPriority: a non-urgent prefetch cuts AI browse once and it retries', () async {
      final streams = StreamingRunClient(runner, queue: queue);
      var n = 0;
      runner
        ..on(
          id,
          'album',
          (_, _) => ++n == 1 ? Completer<RunOutcome>().future : detail(),
        )
        ..answer(id, 'stream', streamOk());
      final aiAlbum = client.album(
        scripts,
        'a1',
        cancel: RunCancel(),
        aiOptions: const AiRunOptions(yieldsToPriority: true),
      );
      await pumpEventQueue();
      final prefetch = streams.stream(id, 'x', urgent: false);
      await pumpEventQueue();
      expect(runner.cancelled, hasLength(1));
      expect(await prefetch, isA<OnlineOk>());
      expect(await aiAlbum, isA<OnlineOk>());
      expect(runner.calls.map((c) => c.script), ['album', 'stream', 'album']);
    });

    testWidgets(
      'maxWait: AI browse fails busy after maxWait when lane is held',
      (tester) async {
        final streams = StreamingRunClient(runner, queue: queue);
        runner.blockUntilCancelled(id, 'stream');
        final streamCancel = RunCancel();
        final holder = streams.stream(id, 'a', cancel: streamCancel);
        await tester.pump();
        OnlineResult<PageRead>? result;
        final aiRelated = client
            .related(
              scripts,
              't1',
              cancel: RunCancel(),
              aiOptions: const AiRunOptions(
                yieldsToPriority: true,
                maxWait: Duration(seconds: 5),
              ),
            )
            .then((r) => result = r);
        await tester.pump(const Duration(seconds: 4));
        expect(result, isNull);
        await tester.pump(const Duration(seconds: 2));
        expect(result, isNotNull);
        await aiRelated;
        expect(failed(result!).kind, OnlineFailureKind.busy);
        expect(runner.calls.map((c) => c.script), ['stream']);
        streamCancel.cancel();
        await holder;
      },
    );

    test('refreshAlbums: false skips refresh; default caller refreshes and does not yield to prefetch', () async {
      final refreshed = <List<OnlineCard>>[];
      final refreshClient = OnlineBrowseClient(
        runner,
        queue,
        () => lockedIds(),
        run: <R>(f) async => f(),
        refreshAlbums: (_, cards) async => refreshed.add(cards.toList()),
      );
      runner.answer(id, 'album', detail());
      await refreshClient.album(
        scripts,
        'a1',
        cancel: RunCancel(),
        aiOptions: const AiRunOptions(refreshAlbums: false),
      );
      await pumpEventQueue();
      expect(refreshed, isEmpty);

      // Default caller (no aiOptions) still refreshes albums.
      await refreshClient.album(
        scripts,
        'a1',
        cancel: RunCancel(),
        aiOptions: null,
      );
      await pumpEventQueue();
      expect(refreshed, hasLength(1));

      // Default caller does not yield to a non-urgent prefetch.
      final streams = StreamingRunClient(runner, queue: queue);
      runner
        ..blockUntilCancelled(id, 'home')
        ..answer(id, 'stream', streamOk());
      final homeCancel = RunCancel();
      final tabHome = refreshClient.home(
        scripts,
        cancel: homeCancel,
        aiOptions: null,
      );
      await pumpEventQueue();
      final prefetchCancel = RunCancel();
      final prefetch = streams.stream(
        id,
        'x',
        urgent: false,
        cancel: prefetchCancel,
      );
      await pumpEventQueue();
      expect(runner.cancelled, isEmpty);
      prefetchCancel.cancel();
      await prefetch;
      homeCancel.cancel();
      await tabHome;
    });

    test('onStart and onFinish wire through home, genres, page, album, playlist, artist, related', () async {
      runner
        ..answer(
          id,
          'home',
          RunOk(page().outputJson, contactedHosts: const ['h.example.com']),
        )
        ..answer(
          id,
          'genre',
          RunOk(
            genreList().outputJson,
            contactedHosts: const ['g.example.com'],
          ),
        )
        ..answer(
          id,
          'tab',
          RunOk(page().outputJson, contactedHosts: const ['p.example.com']),
        )
        ..answer(
          id,
          'album',
          RunOk(detail().outputJson, contactedHosts: const ['a.example.com']),
        )
        ..answer(
          id,
          'playlist',
          RunOk(detail().outputJson, contactedHosts: const ['pl.example.com']),
        )
        ..answer(
          id,
          'artist',
          RunOk(detail().outputJson, contactedHosts: const ['ar.example.com']),
        )
        ..answer(
          id,
          'related',
          RunOk(page().outputJson, contactedHosts: const ['r.example.com']),
        );
      final started = <String>[];
      final hosts = <List<String>>[];
      final opts = AiRunOptions(
        refreshAlbums: false,
        onStart: (PluginRunRequest req) async {
          started.add(req.script);
          return true;
        },
        onFinish: (RunOutcome o) => hosts.add(o.contactedHosts),
      );
      final cancel = RunCancel();
      await client.home(scripts, cancel: cancel, aiOptions: opts);
      await client.genres(scripts, cancel: cancel, aiOptions: opts);
      await client.page(
        scripts,
        const ScriptCall(installId: id, script: 'tab', input: 'in'),
        cancel: cancel,
        aiOptions: opts,
      );
      await client.album(scripts, 'a1', cancel: cancel, aiOptions: opts);
      await client.playlist(scripts, 'p1', cancel: cancel, aiOptions: opts);
      await client.artist(scripts, 'ar1', cancel: cancel, aiOptions: opts);
      await client.related(scripts, 't1', cancel: cancel, aiOptions: opts);
      expect(started, [
        'home',
        'genre',
        'tab',
        'album',
        'playlist',
        'artist',
        'related',
      ]);
      expect(hosts, [
        ['h.example.com'],
        ['g.example.com'],
        ['p.example.com'],
        ['a.example.com'],
        ['pl.example.com'],
        ['ar.example.com'],
        ['r.example.com'],
      ]);
    });

    test('onStart returning false, throwing, or cancel during await aborts without running', () async {
      runner.answer(id, 'home', page());
      var finished = false;
      final falseResult = await client.home(
        scripts,
        cancel: RunCancel(),
        aiOptions: AiRunOptions(
          onStart: (_) async => false,
          onFinish: (_) => finished = true,
        ),
      );
      expect(falseResult, isA<OnlineAbandoned<HomeRead>>());
      expect(runner.calls, isEmpty);
      expect(finished, isFalse);

      final throwResult = await client.genres(
        scripts,
        cancel: RunCancel(),
        aiOptions: AiRunOptions(
          onStart: (_) async => throw StateError('store full'),
          onFinish: (_) => finished = true,
        ),
      );
      expect(throwResult, isA<OnlineAbandoned>());
      expect(runner.calls, isEmpty);
      expect(runner.rejectedOutputs, isEmpty);
      expect(finished, isFalse);

      final gate = Completer<bool>();
      final cancel = RunCancel();
      final cancelFuture = client.album(
        scripts,
        'a1',
        cancel: cancel,
        aiOptions: AiRunOptions(
          onStart: (_) => gate.future,
          onFinish: (_) => finished = true,
        ),
      );
      await pumpEventQueue();
      cancel.cancel();
      gate.complete(true);
      expect(await cancelFuture, isA<OnlineAbandoned>());
      expect(runner.calls, isEmpty);
      expect(finished, isFalse);
    });
  });
}
