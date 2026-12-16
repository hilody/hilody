import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/online/data/proxy/install_view.dart';
import 'package:hilody/src/online/data/proxy/plugin_playthrough.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/online/data/proxy/stream_refresh.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/online/domain/contract/stream_answer.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';

import '../../lyrics/support/fake_plugin_runner.dart';
import '../../playback/support/manual_open_clock.dart';

const _id = 'inst';
const _host = 'creatornode.audius.co';

/// One `stream` call as the refresh made it; the test completes [result].
class _Call {
  _Call(this.fresh, this.urgent, this.maxWait, this.cancel);

  final bool fresh;
  final bool urgent;
  final Duration? maxWait;
  final RunCancel? cancel;
  final result = Completer<OnlineResult<StreamRead>>();
}

class _Client extends StreamingRunClient {
  _Client() : super(FakePluginRunner());

  final calls = <_Call>[];

  @override
  Future<OnlineResult<StreamRead>> stream(
    String installId,
    String itemId, {
    bool fresh = false,
    RunCancel? cancel,
    bool urgent = true,
    Duration? maxWait,
  }) {
    final call = _Call(fresh, urgent, maxWait, cancel);
    calls.add(call);
    cancel?.listen(() {
      if (!call.result.isCompleted) {
        call.result.complete(const OnlineAbandoned());
      }
    });
    return call.result.future;
  }
}

class _Installs implements InstallLookup {
  InstallView? current = _view;

  @override
  bool get isReady => true;

  @override
  Future<void> get ready async {}

  @override
  InstallView? view(String installId) => current;

  @override
  String? nameOf(String installId) => 'Audius';
}

const _view = InstallView(
  installId: _id,
  name: 'Audius',
  installedAt: 1,
  account: null,
  manifestHosts: {_host},
  consentedHosts: {_host},
);

OnlineResult<StreamRead> _answer({
  StreamContainer container = StreamContainer.mp3,
  DateTime? expiresAt,
  String path = 'a',
}) => OnlineOk(
  StreamPlayable(
    StreamAnswer(
      url: Uri.parse('https://$_host/$path'),
      mimeType: 'audio/mpeg',
      container: container,
      expiresAt: expiresAt,
    ),
  ),
);

void main() {
  late ManualOpenClock clock;
  late _Client client;
  late _Installs installs;
  late Playthrough p;
  late StreamRefresh refresh;
  late List<DateTime> adoptDeadlines;
  late List<InstallView> adoptViews;
  late List<CancelToken> adoptCancels;
  late RemoteFailure? adoptFailure;
  late int swaps;

  /// When set, the adopt waits for it before it returns its swap.
  Completer<void>? adoptHold;

  setUp(() {
    clock = ManualOpenClock();
    client = _Client();
    installs = _Installs();
    adoptDeadlines = [];
    adoptViews = [];
    adoptCancels = [];
    adoptFailure = null;
    adoptHold = null;
    swaps = 0;
    p = Playthrough(
      url: 'u',
      installId: _id,
      gen: 1,
      itemId: 'item',
      limits: const ProxyLimits(),
      clock: clock,
      onCut: (_, _, _) {},
      onEnded: (_) {},
    )..answerGen = 1;
    refresh = StreamRefresh(
      p,
      runs: client,
      installs: installs,
      clock: clock,
      limits: const ProxyLimits(),
      adopt:
          (answer, {required view, required deadline, required cancel}) async {
            adoptDeadlines.add(deadline);
            adoptViews.add(view);
            adoptCancels.add(cancel);
            await adoptHold?.future;
            final failure = adoptFailure;
            if (failure != null) return Err(failure);
            return Ok(() => swaps++);
          },
    );
  });

  DateTime inSeconds(int s) => clock.now().add(Duration(seconds: s));

  Future<void> settle() => Future<void>.delayed(Duration.zero);

  group('single flight', () {
    test('two concurrent forbidden calls make one fresh urgent run', () async {
      final a = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      final b = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      expect(client.calls, hasLength(1));
      expect(client.calls.single.fresh, isTrue);
      expect(client.calls.single.urgent, isTrue);
      client.calls.single.result.complete(_answer());
      expect(await a, isA<Refreshed>());
      expect(await b, isA<Refreshed>());
      expect(p.answerGen, 2);
      expect(adoptDeadlines, hasLength(1));
      expect(clock.pendingTimers, 0);
    });

    test('a joiner is bounded by its own deadline, the run goes on', () async {
      final first = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      final joiner = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(3),
      );
      await settle();
      clock.advance(const Duration(seconds: 3));
      final late = await joiner;
      expect(late, isA<RefreshRefused>());
      expect((late as RefreshRefused).why, RefreshRefusal.noTime);
      expect(client.calls.single.cancel!.isCancelled, isFalse);
      client.calls.single.result.complete(_answer());
      expect(await first, isA<Refreshed>());
      expect(clock.pendingTimers, 0);
    });

    test('a new run starts after the first one ended', () async {
      final a = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      client.calls[0].result.complete(_answer());
      await a;
      final b = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      expect(client.calls, hasLength(2));
      client.calls[1].result.complete(_answer());
      await b;
      expect(p.answerGen, 3);
    });
  });

  group('early', () {
    test('runs in the background: fresh, not urgent', () async {
      final r = refresh.refresh(RefreshCause.early, deadline: inSeconds(40));
      await settle();
      expect(client.calls.single.fresh, isTrue);
      expect(client.calls.single.urgent, isFalse);
      client.calls.single.result.complete(_answer());
      expect(await r, isA<Refreshed>());
    });

    test('at most once per answer generation, outside the cap', () async {
      Future<RefreshResult> early() =>
          refresh.refresh(RefreshCause.early, deadline: inSeconds(40));
      final first = early();
      await settle();
      client.calls.single.result.complete(
        const OnlineFailed(OnlineFailure(OnlineFailureKind.network)),
      );
      expect(await first, isA<RefreshFailed>());
      final again = await early();
      expect((again as RefreshRefused).why, RefreshRefusal.earlyDone);
      expect(client.calls, hasLength(1));
      // The failed early run did not use the reactive cap.
      for (var i = 0; i < 3; i++) {
        final r = refresh.refresh(
          RefreshCause.forbidden,
          deadline: inSeconds(40),
        );
        await settle();
        client.calls.last.result.complete(_answer());
        expect(await r, isA<Refreshed>());
      }
    });

    test('a new answer allows one more early run', () async {
      final a = refresh.refresh(RefreshCause.early, deadline: inSeconds(40));
      await settle();
      client.calls.last.result.complete(_answer());
      await a;
      final b = refresh.refresh(RefreshCause.early, deadline: inSeconds(40));
      await settle();
      expect(client.calls, hasLength(2));
      client.calls.last.result.complete(_answer());
      expect(await b, isA<Refreshed>());
    });

    test('a 403 never waits for a background run: it is dropped', () async {
      final early = refresh.refresh(
        RefreshCause.early,
        deadline: inSeconds(40),
      );
      await settle();
      final forbidden = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      // The 403 started its own urgent run at once; the early one is cut.
      expect(client.calls, hasLength(2));
      expect(client.calls[0].urgent, isFalse);
      expect(client.calls[0].cancel!.isCancelled, isTrue);
      expect(client.calls[1].urgent, isTrue);
      expect(await early, isA<RefreshAbandoned>());
      client.calls[1].result.complete(_answer());
      expect(await forbidden, isA<Refreshed>());
      expect(p.answerGen, 2);
      expect(adoptDeadlines, hasLength(1));
      expect(clock.pendingTimers, 0);
    });

    test('a joiner of the urgent run shares it after the drop', () async {
      final early = refresh.refresh(
        RefreshCause.early,
        deadline: inSeconds(40),
      );
      await settle();
      final forbidden = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      final joiner = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      expect(client.calls, hasLength(2));
      client.calls[1].result.complete(_answer(path: 'urgent'));
      expect(await forbidden, isA<Refreshed>());
      expect(await joiner, isA<Refreshed>());
      expect(await early, isA<RefreshAbandoned>());
      expect(adoptDeadlines, hasLength(1));
    });

    test('an early answer that lands after the drop is not adopted', () async {
      final early = refresh.refresh(
        RefreshCause.early,
        deadline: inSeconds(40),
      );
      await settle();
      // The early answer is delivered and the 403 drops the run in the same
      // turn: the run sees its answer only after it was cancelled.
      client.calls[0].result.complete(_answer(path: 'early'));
      final forbidden = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      expect(await early, isA<RefreshAbandoned>());
      expect(adoptDeadlines, isEmpty);
      expect(p.answerGen, 1);
      client.calls[1].result.complete(_answer(path: 'urgent'));
      expect(await forbidden, isA<Refreshed>());
      expect(adoptDeadlines, hasLength(1));
      expect(p.answerGen, 2);
    });

    test('a 403 refused for lack of time leaves the early run alone', () async {
      final early = refresh.refresh(
        RefreshCause.early,
        deadline: inSeconds(40),
      );
      await settle();
      final forbidden = await refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(7),
      );
      expect((forbidden as RefreshRefused).why, RefreshRefusal.noTime);
      expect(client.calls, hasLength(1));
      expect(client.calls.single.cancel!.isCancelled, isFalse);
      client.calls.single.result.complete(_answer());
      expect(await early, isA<Refreshed>());
      expect(p.answerGen, 2);
    });
  });

  group('caps and refusals', () {
    test('the fourth forbidden refresh is capSpent', () async {
      for (var i = 0; i < 3; i++) {
        final r = refresh.refresh(
          RefreshCause.forbidden,
          deadline: inSeconds(40),
        );
        await settle();
        client.calls.last.result.complete(_answer());
        await r;
      }
      final r = await refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      expect((r as RefreshRefused).why, RefreshRefusal.capSpent);
      expect(client.calls, hasLength(3));
    });

    test(
      'a noTime refusal spends neither the cap nor the early slot',
      () async {
        for (var i = 0; i < 4; i++) {
          final r = await refresh.refresh(
            RefreshCause.forbidden,
            deadline: inSeconds(7),
          );
          expect((r as RefreshRefused).why, RefreshRefusal.noTime);
        }
        final e = await refresh.refresh(
          RefreshCause.early,
          deadline: inSeconds(7),
        );
        expect((e as RefreshRefused).why, RefreshRefusal.noTime);
        expect(client.calls, isEmpty);
        // The whole cap and the early run are still there.
        final early = refresh.refresh(
          RefreshCause.early,
          deadline: inSeconds(40),
        );
        await settle();
        client.calls.last.result.complete(_answer());
        expect(await early, isA<Refreshed>());
        for (var i = 0; i < 3; i++) {
          final r = refresh.refresh(
            RefreshCause.forbidden,
            deadline: inSeconds(40),
          );
          await settle();
          client.calls.last.result.complete(_answer());
          expect(await r, isA<Refreshed>());
        }
      },
    );

    test('less than the reserve left is noTime and runs nothing', () async {
      final r = await refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(7),
      );
      expect((r as RefreshRefused).why, RefreshRefusal.noTime);
      expect(client.calls, isEmpty);
    });

    test('an ended playthrough is refused', () async {
      p.end();
      final r = await refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      expect((r as RefreshRefused).why, RefreshRefusal.ended);
      expect(client.calls, isEmpty);
    });

    test('a dead playthrough is refused', () async {
      p.dead = RemoteFailure(
        RemoteFailureKind.track,
        installId: _id,
        sourceName: 'Audius',
      );
      final r = await refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      expect((r as RefreshRefused).why, RefreshRefusal.ended);
    });
  });

  group('failures', () {
    test(
      'the run deadline cancels it: busy timeout, nothing adopted',
      () async {
        final r = refresh.refresh(
          RefreshCause.forbidden,
          deadline: inSeconds(30),
        );
        await settle();
        // 30 s minus the 8 s reserve leaves 22 s for the resolve.
        clock.advance(const Duration(seconds: 22));
        final out = await r;
        final failure = (out as RefreshFailed).failure;
        expect(failure.kind, RemoteFailureKind.busy);
        expect(failure.code, 'timeout');
        expect(client.calls.single.cancel!.isCancelled, isTrue);
        expect(adoptDeadlines, isEmpty);
        expect(p.answerGen, 1);
        expect(clock.pendingTimers, 0);
      },
    );

    test('the queue wait follows the time left', () async {
      final r = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(15),
      );
      await settle();
      expect(client.calls.single.maxWait, const Duration(seconds: 7));
      client.calls.single.result.complete(_answer());
      await r;
    });

    test('a rate limit keeps its class', () async {
      final r = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      client.calls.single.result.complete(
        const OnlineFailed(OnlineFailure(OnlineFailureKind.rateLimited)),
      );
      final out = await r;
      expect(
        (out as RefreshFailed).failure.kind,
        RemoteFailureKind.rateLimited,
      );
      expect(p.answerGen, 1);
    });

    test('a removed install fails without a run', () async {
      installs.current = null;
      final out = await refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      expect(
        (out as RefreshFailed).failure.kind,
        RemoteFailureKind.sourceRemoved,
      );
      expect(client.calls, isEmpty);
    });

    test('a reinstalled install (other generation) fails too', () async {
      installs.current = const InstallView(
        installId: _id,
        name: 'Audius',
        installedAt: 2,
        account: null,
        manifestHosts: {_host},
        consentedHosts: {_host},
      );
      final out = await refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      expect(out, isA<RefreshFailed>());
    });

    test('an adopt that refuses fails and keeps the generation', () async {
      adoptFailure = RemoteFailure(
        RemoteFailureKind.track,
        installId: _id,
        sourceName: 'Audius',
        code: 'bad-answer',
      );
      final r = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      client.calls.single.result.complete(_answer());
      expect((await r as RefreshFailed).failure.code, 'bad-answer');
      expect(p.answerGen, 1);
    });
  });

  group('lifetime', () {
    test('ending the playthrough mid-run abandons it, no adopt', () async {
      final r = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      p.end();
      expect(await r, isA<RefreshAbandoned>());
      expect(client.calls.single.cancel!.isCancelled, isTrue);
      expect(adoptDeadlines, isEmpty);
      expect(clock.pendingTimers, 0);
    });

    test('an answer that arrives after the end is dropped', () async {
      final r = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      p.ended = true;
      client.calls.single.result.complete(_answer());
      expect(await r, isA<RefreshAbandoned>());
      expect(adoptDeadlines, isEmpty);
      expect(p.answerGen, 1);
    });

    test('the link to the playthrough is removed when a run ends', () async {
      final base = p.token.listenerCount;
      final r = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      expect(p.token.listenerCount, base + 1);
      client.calls.single.result.complete(_answer());
      await r;
      expect(p.token.listenerCount, base);
      // Cancelling the playthrough later does not touch the finished run.
      p.token.cancel();
      expect(client.calls.single.cancel!.isCancelled, isFalse);
    });

    test('the link is removed after a failed run too', () async {
      final base = p.token.listenerCount;
      final r = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      client.calls.single.result.complete(
        const OnlineFailed(OnlineFailure(OnlineFailureKind.network)),
      );
      await r;
      expect(p.token.listenerCount, base);
    });
  });

  group('answer generation and validity', () {
    test('a refresh sets the new validity', () async {
      final expiry = clock.now().add(const Duration(minutes: 30));
      final r = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      client.calls.single.result.complete(_answer(expiresAt: expiry));
      final out = await r as Refreshed;
      expect(out.gen, 2);
      expect(p.validUntil, expiry.subtract(const Duration(minutes: 2)));
    });

    test('an answer inside the margin leaves the validity unknown', () async {
      final r = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      client.calls.single.result.complete(
        _answer(expiresAt: clock.now().add(const Duration(minutes: 1))),
      );
      await r;
      expect(p.validUntil, isNull);
    });
  });

  group('the swap', () {
    test('runs with the generation bump in one step', () async {
      int? seen;
      final sync = StreamRefresh(
        p,
        runs: client,
        installs: installs,
        clock: clock,
        limits: const ProxyLimits(),
        adopt: (answer, {required view, required deadline, required cancel}) {
          return Ok(() {
            // Runs after the current synchronous block, before any later turn.
            scheduleMicrotask(() => seen = p.answerGen);
          });
        },
      );
      final r = sync.refresh(RefreshCause.forbidden, deadline: inSeconds(40));
      await settle();
      client.calls.single.result.complete(_answer());
      await r;
      expect(seen, 2);
    });

    test('is not run before the adopt returns it', () async {
      adoptHold = Completer<void>();
      final r = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      client.calls.single.result.complete(_answer());
      await settle();
      expect(adoptDeadlines, hasLength(1));
      expect(swaps, 0);
      expect(p.answerGen, 1);
      adoptHold!.complete();
      expect(await r, isA<Refreshed>());
      expect(swaps, 1);
      expect(p.answerGen, 2);
    });

    test('of a run dropped while its adopt awaits never runs', () async {
      adoptHold = Completer<void>();
      final early = refresh.refresh(
        RefreshCause.early,
        deadline: inSeconds(40),
      );
      await settle();
      client.calls[0].result.complete(_answer(path: 'early'));
      await settle();
      expect(adoptCancels, hasLength(1));
      // The 403 drops the early run while it reloads.
      final forbidden = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      expect(adoptCancels.single.isCancelled, isTrue);
      expect(client.calls, hasLength(2));
      client.calls[1].result.complete(_answer(path: 'urgent'));
      await settle();
      // Both adopts return Ok once released; only the urgent swap runs.
      adoptHold!.complete();
      expect(await early, isA<RefreshAbandoned>());
      expect(await forbidden, isA<Refreshed>());
      expect(swaps, 1);
      expect(p.answerGen, 2);
    });
  });

  group('the install view of the adopt', () {
    test('is read after the resolve: an update keeps the generation', () async {
      final r = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      const updated = InstallView(
        installId: _id,
        name: 'Audius',
        installedAt: 1,
        account: null,
        manifestHosts: {_host, 'new.example.com'},
        consentedHosts: {_host, 'new.example.com'},
      );
      installs.current = updated;
      client.calls.single.result.complete(_answer());
      expect(await r, isA<Refreshed>());
      expect(adoptViews.single, same(updated));
    });

    test('reinstalled or removed during the resolve: source removed', () async {
      for (final after in <InstallView?>[
        null,
        const InstallView(
          installId: _id,
          name: 'Audius',
          installedAt: 2,
          account: null,
          manifestHosts: {_host},
          consentedHosts: {_host},
        ),
      ]) {
        final fresh = Playthrough(
          url: 'u',
          installId: _id,
          gen: 1,
          itemId: 'item',
          limits: const ProxyLimits(),
          clock: clock,
          onCut: (_, _, _) {},
          onEnded: (_) {},
        )..answerGen = 1;
        installs.current = _view;
        final again = StreamRefresh(
          fresh,
          runs: client,
          installs: installs,
          clock: clock,
          limits: const ProxyLimits(),
          adopt: (a, {required view, required deadline, required cancel}) {
            adoptViews.add(view);
            return Ok(() => swaps++);
          },
        );
        final before = client.calls.length;
        final r = again.refresh(
          RefreshCause.forbidden,
          deadline: inSeconds(40),
        );
        await settle();
        installs.current = after;
        client.calls[before].result.complete(_answer());
        final out = await r as RefreshFailed;
        expect(out.failure.kind, RemoteFailureKind.sourceRemoved);
      }
      expect(adoptViews, isEmpty);
      expect(swaps, 0);
    });

    test('ending the playthrough during an async adopt abandons it', () async {
      adoptHold = Completer<void>();
      final base = p.token.listenerCount;
      final r = refresh.refresh(
        RefreshCause.forbidden,
        deadline: inSeconds(40),
      );
      await settle();
      client.calls.single.result.complete(_answer());
      await settle();
      expect(p.token.listenerCount, base + 1);
      p.end();
      adoptHold!.complete();
      expect(await r, isA<RefreshAbandoned>());
      expect(swaps, 0);
      expect(p.answerGen, 1);
      expect(p.token.listenerCount, base);
    });
  });

  group('progressive adopt', () {
    test('swaps the answer and forgets the cached target', () async {
      final answer =
          (_answer(path: 'new') as OnlineOk<StreamRead>).value
              as StreamPlayable;
      final adopted = await adoptProgressive(p)(
        answer.answer,
        view: _view,
        deadline: clock.now(),
        cancel: CancelToken(),
      );
      // Nothing changes until the refresh runs the swap.
      expect(p.answer, isNull);
      (adopted as Ok<void Function(), RemoteFailure?>).value();
      expect(p.answer, same(answer.answer));
      expect(p.target, isNull);
    });

    test('an HLS answer is a bad answer', () async {
      final hls =
          ((_answer(
                    container: StreamContainer.hls,
                  ) as OnlineOk<StreamRead>).value
                  as StreamPlayable)
              .answer;
      final adopted = await adoptProgressive(p)(
        hls,
        view: _view,
        deadline: clock.now(),
        cancel: CancelToken(),
      );
      final failure = (adopted as Err<void Function(), RemoteFailure?>).error;
      expect(failure!.code, 'bad-answer');
      expect(failure.sourceName, 'Audius');
      expect(p.answer, isNull);
    });
  });
}
