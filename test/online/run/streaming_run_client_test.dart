import 'dart:async';
import 'dart:convert';
import 'dart:isolate';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:hilody/src/online/data/run/ai_run_options.dart';
import 'package:hilody/src/online/data/run/install_run_queue.dart';
import 'package:hilody/src/online/data/run/run_reads.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/contract/stream_answer.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/domain/package/plugin_kind.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';
import 'package:hilody/src/plugins/domain/run/run_request.dart';

import '../../lyrics/support/fake_plugin_runner.dart';

const id = 'inst';

/// A runner that holds something no isolate can receive.
class _PortRunner extends FakePluginRunner {
  final port = ReceivePort();
}

RunOk pageOk([int cards = 1, int pad = 0]) => RunOk(
  jsonEncode({
    'items': [
      for (var i = 0; i < cards; i++) {'id': '$i', 'title': 'Song $i'},
    ],
    if (pad > 0) 'next': 'x' * pad,
  }),
);

RunOk streamOk([String mime = 'audio/mpeg']) => RunOk(
  jsonEncode({'url': 'https://cdn.example.com/a.mp3', 'mimeType': mime}),
);

T value<T>(OnlineResult<T> r) => (r as OnlineOk<T>).value;
OnlineFailure failed<T>(OnlineResult<T> r) => (r as OnlineFailed<T>).failure;

void main() {
  late FakePluginRunner runner;
  late int isolateCalls;
  late StreamingRunClient client;

  setUp(() {
    runner = FakePluginRunner();
    isolateCalls = 0;
    client = StreamingRunClient(
      runner,
      run: <R>(f) async {
        isolateCalls++;
        return f();
      },
    );
  });

  group('requests', () {
    test('every script: no input log, streaming kind, own timeout', () async {
      runner
        ..answer(id, 'music.search', pageOk())
        ..answer(id, 'music.stream', streamOk())
        ..answer(id, 'music.suggest', RunOk(jsonEncode(['a'])));
      await client.search(id, 'q', aiOptions: null);
      await client.stream(id, 'i');
      await client.autocomplete(id, 'q');
      final byScript = {for (final c in runner.calls) c.script: c};
      expect(byScript.keys, {'music.search', 'music.stream', 'music.suggest'});
      for (final c in runner.calls) {
        expect(c.logInput, isFalse, reason: c.script);
        expect(c.kinds, {PluginKind.streaming});
        expect(c.webSession, isTrue, reason: c.script);
      }
      expect(byScript['music.suggest']!.timeout, autocompleteTimeout);
      expect(byScript['music.suggest']!.timeout, const Duration(seconds: 5));
      expect(byScript['music.search']!.timeout, const Duration(seconds: 20));
      expect(byScript['music.stream']!.timeout, const Duration(seconds: 20));
      expect(byScript['music.suggest']!.persistStorage, isFalse);
      expect(byScript['music.search']!.persistStorage, isTrue);
      expect(byScript['music.stream']!.persistStorage, isTrue);
    });

    test('a search may keep a rate limit from pausing the plugin', () async {
      runner.answer(id, 'music.search', pageOk());
      await client.search(id, 'q', aiOptions: null);
      await client.search(id, 'q', aiOptions: null, pausesOnRateLimit: false);
      expect(runner.calls.map((c) => c.pausesOnRateLimit), [true, false]);
    });

    test('an AI search has no web sign-in, a lyrics run has it', () async {
      runner
        ..answer(id, 'music.search', pageOk())
        ..answer(id, 'music.lyrics', pageOk());
      await client.search(id, 'q', aiOptions: const AiRunOptions());
      await client.lyrics(id, 'i');
      expect(
        [for (final c in runner.calls) (c.script, c.webSession)],
        [('music.search', false), ('music.lyrics', true)],
      );
    });

    test('a stream request is urgent unless it is a prefetch', () async {
      runner.answer(id, 'music.stream', streamOk());
      await client.stream(id, 'i');
      await client.stream(id, 'j', urgent: false);
      expect(runner.calls.map((c) => c.urgent), [true, false]);
      expect(runner.calls.map((c) => c.forPlayback), [true, false]);
    });

    test('input shapes', () async {
      runner
        ..answer(id, 'music.search', pageOk())
        ..answer(id, 'music.stream', streamOk());
      await client.search(id, '  hello  ', aiOptions: null);
      await client.search(id, 'q', next: 'n1', filter: 'f1', aiOptions: null);
      await client.stream(id, 'abc');
      await client.stream(id, 'abc', fresh: true);
      final inputs = runner.calls.map((c) => c.input).toList();
      expect(inputs, [
        {'query': 'hello'},
        {'query': 'q', 'next': 'n1', 'filter': 'f1'},
        {'id': 'abc'},
        {'id': 'abc', 'fresh': true},
      ]);
    });

    test('bad arguments fail the returned future before any run', () async {
      final emptySearch = client.search(id, '   ', aiOptions: null);
      final longSearch = client.search(id, 'a' * 2001, aiOptions: null);
      final emptyStream = client.stream(id, '');
      await expectLater(emptySearch, throwsArgumentError);
      await expectLater(longSearch, throwsArgumentError);
      await expectLater(emptyStream, throwsArgumentError);
      expect(runner.calls, isEmpty);
      runner.answer(id, 'music.search', pageOk());
      expect(
        (await client.search(id, 'a' * 2000, aiOptions: null)),
        isA<OnlineOk<PageRead>>(),
      );
    });

    test('empty autocomplete query runs nothing', () async {
      expect(value(await client.autocomplete(id, '  ')), isEmpty);
      expect(runner.calls, isEmpty);
    });
  });

  group('serial per install', () {
    test('a stream cuts the search in flight, goes first, the search runs '
        'again', () async {
      final gates = <Completer<RunOutcome>>[];
      FakeScript slow(RunOutcome o) => (_, _) {
        final c = Completer<RunOutcome>();
        gates.add(c);
        return c.future.then((_) => o);
      };
      runner
        ..on(id, 'music.search', slow(pageOk()))
        ..on(id, 'music.stream', slow(streamOk()));
      final s1 = client.search(id, 'one', aiOptions: null);
      final s2 = client.search(id, 'two', aiOptions: null);
      final st = client.stream(id, 'x');
      await pumpEventQueue();
      expect(runner.calls.map((c) => c.script), [
        'music.search',
        'music.stream',
      ]);
      gates[1].complete(const RunOk(''));
      await pumpEventQueue();
      expect(runner.calls.map((c) => c.script), [
        'music.search',
        'music.stream',
        'music.search',
      ]);
      expect(runner.calls[2].input, {'query': 'one'});
      gates[2].complete(const RunOk(''));
      await pumpEventQueue();
      expect(runner.calls[3].input, {'query': 'two'});
      gates[3].complete(const RunOk(''));
      final results = await Future.wait([s1, s2, st]);
      expect(results[0], isA<OnlineOk<PageRead>>());
      expect(runner.maxInFlight, 1);
    });

    test('another install is not blocked', () async {
      runner
        ..blockUntilCancelled(id, 'music.search')
        ..answer('other', 'music.search', pageOk());
      final cancel = RunCancel();
      final blocked = client.search(id, 'q', cancel: cancel, aiOptions: null);
      expect(
        await client.search('other', 'q', aiOptions: null),
        isA<OnlineOk<PageRead>>(),
      );
      cancel.cancel();
      expect(await blocked, isA<OnlineAbandoned<PageRead>>());
    });
  });

  group('autocomplete', () {
    test('does not wait for a search in flight', () async {
      runner
        ..blockUntilCancelled(id, 'music.search')
        ..answer(id, 'music.suggest', RunOk(jsonEncode(['a', 'b'])));
      final cancel = RunCancel();
      final search = client.search(id, 'q', cancel: cancel, aiOptions: null);
      await pumpEventQueue();
      expect(value(await client.autocomplete(id, 'q')), ['a', 'b']);
      cancel.cancel();
      await search;
    });

    test('a newer call cancels the older one', () async {
      var n = 0;
      runner.on(id, 'music.suggest', (_, _) {
        if (n++ == 0) return Completer<RunOutcome>().future;
        return RunOk(jsonEncode(['new']));
      });
      final first = client.autocomplete(id, 'ab');
      await pumpEventQueue();
      final second = client.autocomplete(id, 'abc');
      expect(await first, isA<OnlineAbandoned<List<String>>>());
      expect(value(await second), ['new']);
      expect(runner.cancelled, [runner.calls.first]);
    });

    test('cancelAutocomplete abandons the running call', () async {
      runner.blockUntilCancelled(id, 'music.suggest');
      final f = client.autocomplete(id, 'ab');
      await pumpEventQueue();
      client.cancelAutocomplete(id);
      expect(await f, isA<OnlineAbandoned<List<String>>>());
    });

    test('a rejected output fails quietly: no report', () async {
      runner.answer(id, 'music.suggest', const RunOk('{"a":1}'));
      final r = await client.autocomplete(id, 'q');
      expect(failed(r).kind, OnlineFailureKind.invalidOutput);
      expect(runner.rejectedOutputs, isEmpty);
    });
  });

  group('real isolate', () {
    final pad = 'x' * (onlineIsolateThreshold + 1000);

    test(
      'big outputs are read off the isolate with an unsendable client',
      () async {
        final r = _PortRunner();
        addTearDown(r.port.close);
        final real = StreamingRunClient(r);
        final page = jsonEncode({
          'items': [
            {'id': '1', 'title': 'Song 1'},
          ],
          'pad': pad,
        });
        final audio = jsonEncode({
          'url': 'https://cdn.example.com/a.mp3',
          'mimeType': 'audio/mpeg',
          'pad': pad,
        });
        expect(page.length, greaterThan(onlineIsolateThreshold));
        r
          ..answer(id, 'music.search', RunOk(page))
          ..answer(id, 'music.stream', RunOk(audio));
        final found = value(
          await real.search(id, 'q', next: 'n', aiOptions: null),
        );
        expect(found.page.sections.single.cards.single.id, '1');
        final played = value(await real.stream(id, 'x'));
        expect(
          (played as StreamPlayable).answer.container,
          StreamContainer.mp3,
        );
      },
    );
  });

  group('stream queue wait', () {
    testWidgets('maxWait replaces the default wait', (tester) async {
      runner.blockUntilCancelled(id, 'music.stream');
      final running = RunCancel();
      final blocker = client.stream(id, 'a', cancel: running);
      await tester.pump();
      OnlineResult<StreamRead>? result;
      final stream = client
          .stream(id, 'x', maxWait: const Duration(seconds: 12))
          .then((r) => result = r);
      await tester.pump(const Duration(seconds: 6));
      expect(result, isNull);
      await tester.pump(const Duration(seconds: 7));
      await stream;
      expect(failed(result!).kind, OnlineFailureKind.busy);
      running.cancel();
      await blocker;
    });

    testWidgets('behind a running stream: busy after 5 s, never run', (
      tester,
    ) async {
      runner.blockUntilCancelled(id, 'music.stream');
      final running = RunCancel();
      final blocker = client.stream(id, 'a', cancel: running);
      await tester.pump();
      OnlineResult<StreamRead>? result;
      final stream = client.stream(id, 'x').then((r) => result = r);
      await tester.pump(const Duration(seconds: 4));
      expect(result, isNull);
      await tester.pump(const Duration(seconds: 2));
      await stream;
      expect(failed(result!).kind, OnlineFailureKind.busy);
      expect(failed(result!).failureClass, OnlineFailureClass.source);
      expect(runner.calls.map((c) => c.script), ['music.stream']);
      running.cancel();
      await blocker;
    });

    testWidgets('a caller cancel while waiting is abandoned, not busy', (
      tester,
    ) async {
      runner.blockUntilCancelled(id, 'music.stream');
      final running = RunCancel();
      final blocker = client.stream(id, 'a', cancel: running);
      await tester.pump();
      final waiting = RunCancel();
      final stream = client.stream(id, 'x', cancel: waiting);
      await tester.pump(const Duration(seconds: 1));
      waiting.cancel();
      expect(await stream, isA<OnlineAbandoned<StreamRead>>());
      running.cancel();
      await blocker;
    });
  });

  test('argument errors never carry the query', () {
    const secret = 'my private query';
    final long = '$secret${'a' * 2000}';
    for (final call in [
      () => client.search(id, long, aiOptions: null),
      () => client.search(id, '  ', aiOptions: null),
      () => client.autocomplete(id, long),
    ]) {
      expect(
        call,
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.toString(),
            'text',
            isNot(contains('private')),
          ),
        ),
      );
    }
  });

  group('cancel', () {
    test('while queued: abandoned, the runner never sees the call', () async {
      runner.blockUntilCancelled(id, 'music.search');
      final running = RunCancel();
      final first = client.search(id, 'one', cancel: running, aiOptions: null);
      await pumpEventQueue();
      final queued = RunCancel();
      final second = client.search(id, 'two', cancel: queued, aiOptions: null);
      await pumpEventQueue();
      queued.cancel();
      expect(await second, isA<OnlineAbandoned<PageRead>>());
      expect(runner.calls, hasLength(1));
      running.cancel();
      expect(await first, isA<OnlineAbandoned<PageRead>>());
    });

    test('while running: the token reaches the runner', () async {
      runner.blockUntilCancelled(id, 'music.stream');
      final cancel = RunCancel();
      final f = client.stream(id, 'x', cancel: cancel);
      await pumpEventQueue();
      cancel.cancel();
      expect(await f, isA<OnlineAbandoned<StreamRead>>());
      expect(runner.cancelled, hasLength(1));
    });
  });

  group('reading', () {
    test(
      'rejected output: invalidOutput and one fixed-reason report',
      () async {
        runner.answer(id, 'music.search', const RunOk('[1]'));
        final r = await client.search(id, 'q', aiOptions: null);
        expect(failed(r).kind, OnlineFailureKind.invalidOutput);
        expect(runner.rejectedOutputs, hasLength(1));
        expect(runner.rejectedOutputs.single.$1, id);
        expect(runner.rejectedOutputs.single.$2, 'music.search');
        expect(
          runner.rejectedOutputs.single.$3,
          'search output must be an object',
        );
      },
    );

    test('rejected stream output is reported under its script', () async {
      runner.answer(id, 'music.stream', const RunOk('nope'));
      expect(
        failed(await client.stream(id, 'x')).kind,
        OnlineFailureKind.invalidOutput,
      );
      expect(runner.rejectedOutputs.single.$2, 'music.stream');
    });

    test(
      'a page with dropped cards is ok and its summary is reported',
      () async {
        runner.answer(
          id,
          'music.search',
          RunOk(
            jsonEncode({
              'items': [
                {'id': '1', 'title': 'Ok'},
                {'title': 'no id'},
              ],
            }),
          ),
        );
        final read = value(await client.search(id, 'q', aiOptions: null));
        expect(read.notes, isNotEmpty);
        expect(runner.rejectedOutputs.single.$3, read.rejectionSummary);
      },
    );

    test('empty page with a network failure inside is a failure', () async {
      runner.answer(
        id,
        'music.search',
        RunOk(
          jsonEncode({'items': []}),
          fetchFailure: const FetchFailureInfo(kind: FetchFailureKind.network),
        ),
      );
      final r = await client.search(id, 'q', aiOptions: null);
      expect(failed(r).kind, OnlineFailureKind.network);
    });

    test('non-empty page with the same failure is ok', () async {
      runner.answer(
        id,
        'music.search',
        RunOk(
          pageOk().outputJson,
          fetchFailure: const FetchFailureInfo(kind: FetchFailureKind.network),
        ),
      );
      expect(
        await client.search(id, 'q', aiOptions: null),
        isA<OnlineOk<PageRead>>(),
      );
    });

    test('an HLS stream is a playable hls answer, mp2t unsupported', () async {
      runner.answer(id, 'music.stream', streamOk('application/x-mpegurl'));
      final hls = value(await client.stream(id, 'x'));
      expect((hls as StreamPlayable).answer.container, StreamContainer.hls);
      runner.answer(id, 'music.stream', streamOk('video/mp2t'));
      final read = value(await client.stream(id, 'x'));
      expect(read, isA<StreamUnsupported>());
      expect((read as StreamUnsupported).mediaType, 'video/mp2t');
    });

    test('failures from the outcome come back as failed', () async {
      runner.answer(
        id,
        'music.stream',
        const RunScriptError(RunErrorKind.auth, 'm'),
      );
      expect(
        failed(await client.stream(id, 'x')).kind,
        OnlineFailureKind.authRequired,
      );
      runner.answer(id, 'music.search', const RunBusy());
      expect(
        failed(await client.search(id, 'q', aiOptions: null)).kind,
        OnlineFailureKind.busy,
      );
    });

    test(
      'large output goes through the isolate runner, small does not',
      () async {
        runner.answer(id, 'music.search', pageOk(1));
        await client.search(id, 'q', aiOptions: null);
        expect(isolateCalls, 0);
        runner.answer(
          id,
          'music.search',
          RunOk(
            jsonEncode({
              'items': [
                {
                  'id': '1',
                  'title': 'T',
                  'subtitle': 'x' * (onlineIsolateThreshold),
                },
              ],
            }),
          ),
        );
        expect(
          await client.search(id, 'q', aiOptions: null),
          isA<OnlineResult<PageRead>>(),
        );
        expect(isolateCalls, 1);
      },
    );
  });

  group('a stream cutting a search', () {
    FakeScript firstBlocksThen(RunOutcome o) {
      var n = 0;
      return (_, _) => ++n == 1 ? Completer<RunOutcome>().future : o;
    }

    test(
      'cut once: the search runs again and its result is returned',
      () async {
        runner
          ..on(id, 'music.search', firstBlocksThen(pageOk()))
          ..answer(id, 'music.stream', streamOk());
        final search = client.search(id, 'q', aiOptions: null);
        await pumpEventQueue();
        final stream = client.stream(id, 'x');
        expect(await search, isA<OnlineOk<PageRead>>());
        expect(await stream, isA<OnlineOk<StreamRead>>());
        expect(runner.calls.map((c) => c.script), [
          'music.search',
          'music.stream',
          'music.search',
        ]);
      },
    );

    test('cut by two songs in a row: the search still answers', () async {
      var n = 0;
      runner
        ..on(
          id,
          'music.search',
          (_, _) => ++n <= 2 ? Completer<RunOutcome>().future : pageOk(),
        )
        ..answer(id, 'music.stream', streamOk());
      final search = client.search(id, 'q', aiOptions: null);
      await pumpEventQueue();
      await client.stream(id, 'one');
      await pumpEventQueue();
      await client.stream(id, 'two');
      expect(await search, isA<OnlineOk<PageRead>>());
      expect(runner.callsOf(id, 'music.search'), 3);
    });

    test(
      'the caller cancelling wins over the cut: abandoned, one run',
      () async {
        runner
          ..blockUntilCancelled(id, 'music.search')
          ..answer(id, 'music.stream', streamOk());
        final cancel = RunCancel();
        final search = client.search(id, 'q', cancel: cancel, aiOptions: null);
        await pumpEventQueue();
        cancel.cancel();
        await client.stream(id, 'x');
        expect(await search, isA<OnlineAbandoned<PageRead>>());
        expect(runner.callsOf(id, 'music.search'), 1);
      },
    );

    test('a prefetch (not urgent) cuts nothing', () async {
      runner
        ..blockUntilCancelled(id, 'music.search')
        ..answer(id, 'music.stream', streamOk());
      final running = RunCancel();
      final search = client.search(id, 'q', cancel: running, aiOptions: null);
      await pumpEventQueue();
      final waiting = RunCancel();
      final prefetch = client.stream(id, 'x', urgent: false, cancel: waiting);
      await pumpEventQueue();
      expect(runner.cancelled, isEmpty);
      waiting.cancel();
      expect(await prefetch, isA<OnlineAbandoned<StreamRead>>());
      running.cancel();
      expect(await search, isA<OnlineAbandoned<PageRead>>());
    });

    test('a stream in flight is never cut', () async {
      var n = 0;
      runner.on(
        id,
        'music.stream',
        (_, _) => ++n == 1 ? Completer<RunOutcome>().future : streamOk(),
      );
      final running = RunCancel();
      final first = client.stream(id, 'a', cancel: running);
      await pumpEventQueue();
      final second = client.stream(id, 'b');
      await pumpEventQueue();
      expect(runner.cancelled, isEmpty);
      running.cancel();
      expect(await first, isA<OnlineAbandoned<StreamRead>>());
      expect(await second, isA<OnlineOk<StreamRead>>());
    });
  });

  test('the queue is idle after calls end', () async {
    final queue = InstallRunQueue();
    final c = StreamingRunClient(runner, queue: queue);
    runner.answer(id, 'music.search', pageOk());
    await c.search(id, 'q', aiOptions: null);
    expect(queue.isIdle(id), isTrue);
  });

  test('reportProxyFailure reaches the runner', () {
    client.reportProxyFailure(id, kind: 'server', message: 'proxy http-403');
    expect(runner.proxyFailures, [(id, 'server', 'proxy http-403')]);
  });

  group('search Free lock', () {
    test('locked install before queueing runs nothing', () async {
      final lockedClient = StreamingRunClient(
        runner,
        run: <R>(f) async => f(),
        lockedIds: () async => {id},
      );
      runner.answer(id, 'music.search', pageOk());
      final r = await lockedClient.search(id, 'q', aiOptions: null);
      expect(failed(r).kind, OnlineFailureKind.noScript);
      expect(runner.calls, isEmpty);
    });

    test('lock reader throwing before queueing fails closed', () async {
      final lockedClient = StreamingRunClient(
        runner,
        run: <R>(f) async => f(),
        lockedIds: () async => throw StateError('db closed'),
      );
      runner.answer(id, 'music.search', pageOk());
      final r = await lockedClient.search(id, 'q', aiOptions: null);
      expect(failed(r).kind, OnlineFailureKind.noScript);
      expect(runner.calls, isEmpty);
    });

    test('install locked while queued: noScript at turn, no run', () async {
      var locked = <String>{};
      final queue = InstallRunQueue();
      final lockedClient = StreamingRunClient(
        runner,
        queue: queue,
        run: <R>(f) async => f(),
        lockedIds: () async => locked,
      );
      runner.blockUntilCancelled(id, 'music.search');
      final running = RunCancel();
      final first = lockedClient.search(
        id,
        'one',
        cancel: running,
        aiOptions: null,
      );
      await pumpEventQueue();
      var started = false;
      final second = lockedClient.search(
        id,
        'two',
        aiOptions: AiRunOptions(
          onStart: (_) async {
            started = true;
            return true;
          },
        ),
      );
      await pumpEventQueue();
      locked = {id};
      running.cancel();
      await first;
      expect(failed(await second).kind, OnlineFailureKind.noScript);
      expect(started, isFalse);
      expect(runner.calls.map((c) => c.input), [
        {'query': 'one'},
      ]);
    });

    test('lock reader throwing at queue turn fails closed', () async {
      var fail = false;
      final queue = InstallRunQueue();
      final lockedClient = StreamingRunClient(
        runner,
        queue: queue,
        run: <R>(f) async => f(),
        lockedIds: () async =>
            fail ? throw StateError('db closed') : <String>{},
      );
      runner.blockUntilCancelled(id, 'music.search');
      final running = RunCancel();
      final first = lockedClient.search(
        id,
        'one',
        cancel: running,
        aiOptions: null,
      );
      await pumpEventQueue();
      final second = lockedClient.search(id, 'two', aiOptions: null);
      await pumpEventQueue();
      fail = true;
      running.cancel();
      await first;
      expect(failed(await second).kind, OnlineFailureKind.noScript);
      expect(runner.calls, hasLength(1));
    });

    test('another install being locked does not block search', () async {
      final lockedClient = StreamingRunClient(
        runner,
        run: <R>(f) async => f(),
        lockedIds: () async => {'other'},
      );
      runner.answer(id, 'music.search', pageOk());
      expect(
        await lockedClient.search(id, 'q', aiOptions: null),
        isA<OnlineOk<PageRead>>(),
      );
    });
  });

  group('AiRunOptions on search', () {
    test('yieldsToPriority: a non-urgent prefetch cuts AI search once and it retries', () async {
      var n = 0;
      runner
        ..on(
          id,
          'music.search',
          (_, _) => ++n == 1 ? Completer<RunOutcome>().future : pageOk(),
        )
        ..answer(id, 'music.stream', streamOk());
      final aiSearch = client.search(
        id,
        'q',
        aiOptions: const AiRunOptions(yieldsToPriority: true),
      );
      await pumpEventQueue();
      final prefetch = client.stream(id, 'x', urgent: false);
      await pumpEventQueue();
      expect(runner.cancelled, hasLength(1));
      expect(await prefetch, isA<OnlineOk<StreamRead>>());
      expect(await aiSearch, isA<OnlineOk<PageRead>>());
      expect(runner.calls.map((c) => c.script), [
        'music.search',
        'music.stream',
        'music.search',
      ]);
    });

    testWidgets(
      'maxWait: AI search fails busy after maxWait when lane stays held',
      (tester) async {
        runner.blockUntilCancelled(id, 'music.stream');
        final running = RunCancel();
        final holder = client.stream(id, 'a', cancel: running);
        await tester.pump();
        OnlineResult<PageRead>? result;
        final aiSearch = client
            .search(
              id,
              'q',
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
        await aiSearch;
        expect(failed(result!).kind, OnlineFailureKind.busy);
        expect(runner.calls.map((c) => c.script), ['music.stream']);
        running.cancel();
        await holder;
      },
    );

    testWidgets(
      'yieldsToPriority + maxWait: cut by prefetch then retry wait past maxWait is busy',
      (tester) async {
        runner
          ..blockUntilCancelled(id, 'music.search')
          ..blockUntilCancelled(id, 'music.stream');
        OnlineResult<PageRead>? result;
        final aiSearch = client
            .search(
              id,
              'q',
              aiOptions: const AiRunOptions(
                yieldsToPriority: true,
                maxWait: Duration(seconds: 5),
              ),
            )
            .then((r) => result = r);
        await tester.pump();
        final streamCancel = RunCancel();
        final prefetch = client.stream(
          id,
          'x',
          urgent: false,
          cancel: streamCancel,
        );
        await tester.pump(const Duration(seconds: 4));
        expect(result, isNull);
        await tester.pump(const Duration(seconds: 2));
        expect(result, isNotNull);
        await aiSearch;
        expect(failed(result!).kind, OnlineFailureKind.busy);
        expect(runner.callsOf(id, 'music.search'), 1);
        streamCancel.cancel();
        await prefetch;
      },
    );

    test('refreshAlbums: false skips refresh; default caller still refreshes and ignores non-urgent prefetch', () async {
      final refreshed = <List<OnlineCard>>[];
      final refreshClient = StreamingRunClient(
        runner,
        run: <R>(f) async => f(),
        refreshAlbums: (_, cards) async => refreshed.add(cards.toList()),
      );
      runner.answer(id, 'music.search', pageOk());
      await refreshClient.search(
        id,
        'ai',
        aiOptions: const AiRunOptions(refreshAlbums: false),
      );
      await pumpEventQueue();
      expect(refreshed, isEmpty);

      // Default caller (no aiOptions) still refreshes albums.
      await refreshClient.search(id, 'tab', aiOptions: null);
      await pumpEventQueue();
      expect(refreshed, hasLength(1));

      // Default caller does not yield to a non-urgent prefetch.
      runner
        ..blockUntilCancelled(id, 'music.search')
        ..answer(id, 'music.stream', streamOk());
      final searchCancel = RunCancel();
      final tabSearch = refreshClient.search(
        id,
        'tab',
        cancel: searchCancel,
        aiOptions: null,
      );
      await pumpEventQueue();
      final prefetchCancel = RunCancel();
      final prefetch = refreshClient.stream(
        id,
        'x',
        urgent: false,
        cancel: prefetchCancel,
      );
      await pumpEventQueue();
      expect(runner.cancelled, isEmpty);
      prefetchCancel.cancel();
      await prefetch;
      searchCancel.cancel();
      await tabSearch;
    });

    test('onStart receives request and onFinish receives RunOutcome with contactedHosts', () async {
      final started = <PluginRunRequest>[];
      final finished = <RunOutcome>[];
      runner.answer(
        id,
        'music.search',
        RunOk(
          pageOk().outputJson,
          contactedHosts: const ['api.example.com'],
          hostsMore: true,
        ),
      );
      final r = await client.search(
        id,
        '  hello  ',
        aiOptions: AiRunOptions(
          onStart: (req) async {
            started.add(req);
            return true;
          },
          onFinish: finished.add,
        ),
      );
      expect(r, isA<OnlineOk<PageRead>>());
      expect(started.single.script, 'music.search');
      expect(started.single.input, {'query': 'hello'});
      expect(finished.single, isA<RunOk>());
      expect(finished.single.contactedHosts, ['api.example.com']);
      expect(finished.single.hostsMore, isTrue);
    });

    test('onStart returning false ends OnlineAbandoned, runner never called, no retry on cut', () async {
      final gate = Completer<bool>();
      var finished = false;
      runner
        ..answer(id, 'music.search', pageOk())
        ..answer(id, 'music.stream', streamOk());
      final aiSearch = client.search(
        id,
        'q',
        aiOptions: AiRunOptions(
          yieldsToPriority: true,
          onStart: (_) => gate.future,
          onFinish: (_) => finished = true,
        ),
      );
      await pumpEventQueue();
      // A priority waiter cuts the flight while onStart is awaited.
      final prefetch = client.stream(id, 'x', urgent: false);
      await pumpEventQueue();
      gate.complete(false);
      expect(await aiSearch, isA<OnlineAbandoned<PageRead>>());
      expect(await prefetch, isA<OnlineOk<StreamRead>>());
      expect(runner.callsOf(id, 'music.search'), 0);
      expect(finished, isFalse);
    });

    test('onStart throwing ends OnlineAbandoned with no report and runner never called', () async {
      var finished = false;
      runner.answer(id, 'music.search', pageOk());
      final r = await client.search(
        id,
        'q',
        aiOptions: AiRunOptions(
          onStart: (_) async => throw StateError('store full'),
          onFinish: (_) => finished = true,
        ),
      );
      expect(r, isA<OnlineAbandoned<PageRead>>());
      expect(runner.calls, isEmpty);
      expect(runner.rejectedOutputs, isEmpty);
      expect(finished, isFalse);
    });

    test(
      'caller cancel during onStart await: runner is never called',
      () async {
        final gate = Completer<bool>();
        var finished = false;
        final cancel = RunCancel();
        runner.answer(id, 'music.search', pageOk());
        final aiSearch = client.search(
          id,
          'q',
          cancel: cancel,
          aiOptions: AiRunOptions(
            onStart: (_) => gate.future,
            onFinish: (_) => finished = true,
          ),
        );
        await pumpEventQueue();
        cancel.cancel();
        gate.complete(true);
        expect(await aiSearch, isA<OnlineAbandoned<PageRead>>());
        expect(runner.calls, isEmpty);
        expect(finished, isFalse);
      },
    );

    test('lock flipping while onStart is held prevents runner dispatch (fail closed)', () async {
      var locked = <String>{};
      final lockedClient = StreamingRunClient(
        runner,
        run: <R>(f) async => f(),
        lockedIds: () async => locked,
      );
      final gate = Completer<bool>();
      var finished = false;
      runner.answer(id, 'music.search', pageOk());
      final aiSearch = lockedClient.search(
        id,
        'q',
        aiOptions: AiRunOptions(
          onStart: (_) => gate.future,
          onFinish: (_) => finished = true,
        ),
      );
      await pumpEventQueue();
      locked = {id};
      gate.complete(true);
      expect(failed(await aiSearch).kind, OnlineFailureKind.noScript);
      expect(runner.calls, isEmpty);
      expect(finished, isFalse);
    });

    test('lock reader throwing after onStart returns true fails closed without dispatching', () async {
      var fail = false;
      final lockedClient = StreamingRunClient(
        runner,
        run: <R>(f) async => f(),
        lockedIds: () async =>
            fail ? throw StateError('db closed') : <String>{},
      );
      final gate = Completer<bool>();
      runner.answer(id, 'music.search', pageOk());
      final aiSearch = lockedClient.search(
        id,
        'q',
        aiOptions: AiRunOptions(onStart: (_) => gate.future),
      );
      await pumpEventQueue();
      fail = true;
      gate.complete(true);
      expect(failed(await aiSearch).kind, OnlineFailureKind.noScript);
      expect(runner.calls, isEmpty);
    });

    test('stalled onStart is aborted immediately when priority request cuts it; late true never dispatches', () async {
      final gate = Completer<bool>();
      var finished = false;
      runner
        ..answer(id, 'music.search', pageOk())
        ..answer(id, 'music.stream', streamOk());
      final aiSearch = client.search(
        id,
        'q',
        aiOptions: AiRunOptions(
          yieldsToPriority: true,
          onStart: (_) => gate.future,
          onFinish: (_) => finished = true,
        ),
      );
      await pumpEventQueue();
      // Priority request arrives while onStart stays pending.
      final prefetch = client.stream(id, 'x', urgent: false);
      expect(await prefetch, isA<OnlineOk<StreamRead>>());
      expect(await aiSearch, isA<OnlineAbandoned<PageRead>>());
      // Late true after cancel must never dispatch or call onFinish.
      gate.complete(true);
      await pumpEventQueue();
      expect(runner.callsOf(id, 'music.search'), 0);
      expect(runner.callsOf(id, 'music.stream'), 1);
      expect(finished, isFalse);
    });

    testWidgets(
      'stalled onStart times out after 5 s as abandoned so waiting priority request runs; late true never dispatches',
      (tester) async {
        final gate = Completer<bool>();
        var finished = false;
        runner
          ..answer(id, 'music.search', pageOk())
          ..answer(id, 'music.stream', streamOk());
        OnlineResult<PageRead>? aiResult;
        final aiSearch = client
            .search(
              id,
              'q',
              aiOptions: AiRunOptions(
                yieldsToPriority: false,
                onStart: (_) => gate.future,
                onFinish: (_) => finished = true,
              ),
            )
            .then((r) => aiResult = r);
        await tester.pump();
        // Non-urgent prefetch waits behind non-yielding search without cutting.
        OnlineResult<StreamRead>? streamResult;
        final prefetch = client
            .stream(
              id,
              'x',
              urgent: false,
              maxWait: const Duration(seconds: 10),
            )
            .then((r) => streamResult = r);
        await tester.pump(const Duration(seconds: 4));
        expect(aiResult, isNull);
        expect(streamResult, isNull);
        await tester.pump(onStartTimeout);
        expect(aiResult, isA<OnlineAbandoned<PageRead>>());
        expect(streamResult, isA<OnlineOk<StreamRead>>());
        await aiSearch;
        await prefetch;
        expect(runner.rejectedOutputs, isEmpty);
        // Late true after timeout must never dispatch.
        gate.complete(true);
        await tester.pump();
        expect(runner.callsOf(id, 'music.search'), 0);
        expect(runner.callsOf(id, 'music.stream'), 1);
        expect(finished, isFalse);
      },
    );

    test('throwing onFinish logs error type only, keeps first outcome unchanged, and leaves install queue usable', () async {
      final logs = <LogRecord>[];
      final sub = Logger('online.run').onRecord.listen(logs.add);
      addTearDown(sub.cancel);
      final queue = InstallRunQueue();
      final queuedClient = StreamingRunClient(
        runner,
        queue: queue,
        run: <R>(f) async => f(),
      );
      runner
        ..answer(id, 'music.search', pageOk())
        ..answer(id, 'music.stream', streamOk());

      // Throwing a StateError with secret text
      final first = await queuedClient.search(
        id,
        'one',
        aiOptions: AiRunOptions(
          onFinish: (_) => throw StateError('secret-observer-detail'),
        ),
      );
      expect(first, isA<OnlineOk<PageRead>>());
      expect(logs.single.message, contains('StateError'));
      expect(logs.single.message, isNot(contains('secret-observer-detail')));
      expect(queue.isIdle(id), isTrue);

      // Throwing QueueWaitExceeded must NOT become a spurious busy failure
      final second = await queuedClient.search(
        id,
        'two',
        aiOptions: AiRunOptions(
          onFinish: (_) => throw const QueueWaitExceeded(),
        ),
      );
      expect(second, isA<OnlineOk<PageRead>>());
      expect(queue.isIdle(id), isTrue);

      // Subsequent same-install request runs normally
      final third = await queuedClient.stream(id, 'track-1');
      expect(third, isA<OnlineOk<StreamRead>>());
    });
  });
}
