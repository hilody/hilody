import 'dart:async';
import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/proxy/playthroughs.dart';
import 'package:hilody/src/online/data/proxy/stream_refresh.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../support/manual_open_clock.dart';
import '../../support/async_settle.dart';
import '../../online/proxy/support/pump_harness.dart';
import '../../online/proxy/support/proxy_world.dart';
import '../../online/proxy/support/rig_checks.dart';
import '../../online/proxy/support/sniff_bytes.dart';

/// Passes every refresh through and notes its cause.
class _Spy implements StreamRefresh {
  _Spy(this.inner);

  final StreamRefresh inner;
  final causes = <RefreshCause>[];

  @override
  Future<RefreshResult> refresh(
    RefreshCause cause, {
    required DateTime deadline,
  }) {
    causes.add(cause);
    return inner.refresh(cause, deadline: deadline);
  }
}

/// An expired link mid-track: one fresh resolve per incident, then the body
/// goes on from the byte it had reached.
void main() {
  final pr = PumpHarness();
  final logs = RigLogs();

  setUp(logs.start);
  tearDown(() async {
    await pr.close();
    await logs.stopAndCheckToken(pr.w.token.value);
  });

  const size = 20000;
  String sig(int n) => '$streamUrl?sig=$n';

  /// A world whose stream is `sig=1`; the fixture accepts [accepted] only.
  Future<Uri> opened({
    Set<String> accepted = const {'sig=2'},
    ManualOpenClock? clock,
  }) async {
    await pr.start(
      data: mp3Stream(size),
      limits: manualLimits,
      clock: clock ?? ManualOpenClock(),
    );
    pr.w.scriptStream(url: sig(1));
    final u = await pr.opened();
    pr.w.scriptStream(url: sig(2));
    pr.w.fixture.forbidUnless((r) => r.query, accepted);
    return u;
  }

  int streamRuns() => pr.w.runner.callsOf(pr.w.installId, 'music.stream');

  test('an expired link is refreshed once and the body goes on', () async {
    final u = await opened();
    final got = await pr.drain(pr.pumpOf(u));
    expect(got.cut, isFalse);
    expect(sha256.convert(got.bytes), sha256.convert(pr.body));
    expect(streamRuns(), 2);
    final p = pr.w.playthroughs.lookup(pr.w.key(u))!;
    expect(p.answerGen, 2);
    expect(pr.w.failureOf(u), isNull);
    // Everything after the 403 asks the new link.
    final queries = pr.w.fixture.requests.map((r) => r.query).toList();
    expect(queries.last, 'sig=2');
  });

  test('a fresh link that is refused too ends the track, dead', () async {
    final u = await opened(accepted: {'never'});
    final got = await pr.drain(pr.pumpOf(u));
    expect(got.cut, isTrue);
    pr.expectCut(u, code: 'http-403');
    expect(streamRuns(), 2);
    final p = pr.w.playthroughs.lookup(pr.w.key(u))!;
    expect(p.dead, isNotNull);
    // No more upstream requests, whoever asks, and the record stays.
    final requests = pr.w.fixture.requests.length;
    final again = await pr.drain(pr.pumpOf(u));
    expect(again.cut, isTrue);
    expect(pr.w.fixture.requests.length, requests);
    expect(await pr.w.playthroughs.servableNow(pr.w.key(u)), isFalse);
    expect(pr.w.failureOf(u)?.code, 'http-403');
    expect(streamRuns(), 2);

    // A new open of the same url starts a new playthrough and clears it.
    pr.w.fixture.forbidUnless(null, {});
    expect(await pr.w.open(u), isNotNull);
    expect(pr.w.failureOf(u), isNull);
    final fresh = pr.w.playthroughs.lookup(pr.w.key(u))!;
    expect(fresh.dead, isNull);
    expect(identical(fresh, p), isFalse);
  });

  test(
    'a 403 on an older answer reopens with the new one, no refresh',
    () async {
      final u = await opened();
      final hold = Completer<void>();
      // Body B's chunk head waits across the refresh that body A makes.
      pr.w.fixture
        ..holdHead = hold
        ..holdWhere = ((r) => r.range?.startsWith('bytes=7777-') ?? false);
      final b = pr.drain(pr.pumpOf(u, from: 7777, end: 11776));
      await until(
        () => pr.w.fixture.requests.any(
          (r) => r.range?.startsWith('bytes=7777-') ?? false,
        ),
      );
      final a = await pr.drain(pr.pumpOf(u));
      expect(a.cut, isFalse);
      expect(streamRuns(), 2);
      final afterRefresh = pr.w.fixture.requests.length;
      hold.complete();
      final gotB = await b;
      expect(gotB.cut, isFalse);
      expect(gotB.bytes, pr.body.sublist(7777, 11777));
      // B's old request is asked once more from the origin (the old link),
      // then again with the new link; nobody resolved a third time.
      expect(streamRuns(), 2);
      final after = pr.w.fixture.requests.skip(afterRefresh).toList();
      expect(after.map((r) => r.query), ['sig=1', 'sig=2']);
      expect(pr.w.failureOf(u), isNull);
    },
  );

  test('two bodies that meet the same 403 share one refresh', () async {
    final u = await opened();
    final a = pr.drain(pr.pumpOf(u));
    final b = pr.drain(pr.pumpOf(u, from: 12000, end: 15999));
    final both = await Future.wait([a, b]);
    expect(both.map((g) => g.cut), [false, false]);
    expect(both[1].bytes, pr.body.sublist(12000, 16000));
    expect(streamRuns(), 2);
    expect(pr.w.failureOf(u), isNull);
  });

  group('expiry margin', () {
    late ManualOpenClock clock;

    Future<Uri> expiring() async {
      clock = ManualOpenClock();
      await pr.start(data: mp3Stream(size), limits: manualLimits, clock: clock);
      final soon = clock.now().add(const Duration(minutes: 2, seconds: 30));
      pr.w.runner.answer(
        pr.w.installId,
        'music.stream',
        RunOk(
          jsonEncode({
            'url': sig(1),
            'mimeType': 'audio/mpeg',
            'expiresAtMs': soon.millisecondsSinceEpoch,
          }),
        ),
      );
      final u = await pr.opened();
      // The answer is now 30 s from its margin; 40 s later it is inside.
      clock.advance(const Duration(seconds: 40));
      return u;
    }

    test('a link near its expiry is refreshed in the background', () async {
      final u = await expiring();
      final gate = Completer<RunOutcome>();
      pr.w.runner.on(pr.w.installId, 'music.stream', (_, _) => gate.future);
      pr.w.fixture.forbidUnless((r) => r.query, {'sig=1', 'sig=2'});
      // The whole file is served while the fresh run is still going: the
      // open never waited for it.
      final got = await pr.drain(pr.pumpOf(u));
      expect(got.cut, isFalse);
      expect(sha256.convert(got.bytes), sha256.convert(pr.body));
      expect(streamRuns(), 2);
      expect(
        pr.w.fixture.requests.map((r) => r.query).where((q) => q.isNotEmpty),
        everyElement('sig=1'),
      );
      gate.complete(
        RunOk(jsonEncode({'url': sig(2), 'mimeType': 'audio/mpeg'})),
      );
      final p = pr.w.playthroughs.lookup(pr.w.key(u))!;
      await until(() => p.answerGen == 2);
      // Later chunks use the new link.
      final later = await pr.drain(pr.pumpOf(u, from: 5000, end: 9000));
      expect(later.cut, isFalse);
      expect(pr.w.fixture.requests.last.query, 'sig=2');
      expect(streamRuns(), 2);
    });

    test('a background refresh that fails changes nothing', () async {
      final u = await expiring();
      pr.w.runner.answer(pr.w.installId, 'music.stream', const RunBusy());
      final got = await pr.drain(pr.pumpOf(u));
      expect(got.cut, isFalse);
      expect(sha256.convert(got.bytes), sha256.convert(pr.body));
      expect(streamRuns(), 2);
      expect(pr.w.failureOf(u), isNull);
      expect(pr.w.cuts, isEmpty);
    });
  });

  test(
    'an expired link at resume is renewed by its 403, urgent only',
    () async {
      final clock = ManualOpenClock();
      await pr.start(data: mp3Stream(size), limits: manualLimits, clock: clock);
      final soon = clock.now().add(const Duration(minutes: 5));
      pr.w.runner.answer(
        pr.w.installId,
        'music.stream',
        RunOk(
          jsonEncode({
            'url': sig(1),
            'mimeType': 'audio/mpeg',
            'expiresAtMs': soon.millisecondsSinceEpoch,
          }),
        ),
      );
      final u = await pr.opened();
      pr.w.scriptStream(url: sig(2));
      pr.w.fixture.forbidUnless((r) => r.query, {'sig=2'});
      // A long pause: the link is long past its expiry when playing goes on.
      clock.advance(const Duration(minutes: 20));
      final p = pr.w.playthroughs.lookup(pr.w.key(u))!;
      final spy = _Spy(p.refresh!);
      p.refresh = spy;
      final got = await pr.drain(pr.pumpOf(u));
      expect(got.cut, isFalse);
      expect(sha256.convert(got.bytes), sha256.convert(pr.body));
      expect(spy.causes, [RefreshCause.forbidden]);
      expect(streamRuns(), 2);
    },
  );

  test(
    'a size change after a refresh retires the stream; reopen plays',
    () async {
      final u = await opened();
      // Request 1 is the open's head; 2 is the 403; 3 asks the new link and
      // finds another file.
      pr.w.fixture.claimTotal(3, 99999);
      final got = await pr.drain(pr.pumpOf(u));
      expect(got.cut, isTrue);
      final old = pr.w.playthroughs.lookup(pr.w.key(u))!;
      final f = pr.w.failureOf(u)!;
      expect(f.code, 'size-changed');
      // Busy: the track is not marked bad, the stream is retired.
      expect(f.kind, RemoteFailureKind.busy);
      expect(old.dead, same(f));

      // The reload opens a new stream that sniffs the new link and plays.
      expect(await pr.w.open(u), isNotNull);
      expect(pr.w.failureOf(u), isNull);
      final fresh = pr.w.playthroughs.lookup(pr.w.key(u))!;
      expect(identical(fresh, old), isFalse);
      final again = await pr.drain(pr.pumpOf(u, from: 7777, end: 11776));
      expect(again.cut, isFalse);
      expect(again.bytes, pr.body.sublist(7777, 11777));
    },
  );

  test('a body that reads to the end does not erase a dead record', () async {
    await pr.start(
      data: mp3Stream(size),
      limits: manualLimits,
      clock: ManualOpenClock(),
    );
    final u = await pr.opened();
    final hold = Completer<void>();
    pr.w.fixture
      ..holdHead = hold
      ..holdWhere = ((r) => r.range?.startsWith('bytes=19000-') ?? false);
    final tail = pr.drain(pr.pumpOf(u, from: 19000, end: size - 1));
    await until(
      () => pr.w.fixture.requests.any(
        (r) => r.range?.startsWith('bytes=19000-') ?? false,
      ),
    );
    // Another body finds another file with no refresh made: dead.
    pr.w.fixture.claimTotal(pr.w.fixture.requests.length + 1, 99999);
    final head = await pr.drain(pr.pumpOf(u));
    expect(head.cut, isTrue);
    final p = pr.w.playthroughs.lookup(pr.w.key(u))!;
    expect(p.dead?.kind, RemoteFailureKind.track);
    hold.complete();
    await tail;
    expect(pr.w.failureOf(u)?.code, 'size-changed');
  });

  test('the playthrough ending during a refresh records nothing', () async {
    final u = await opened(accepted: {'never'});
    pr.w.runner.blockUntilCancelled(pr.w.installId, 'music.stream');
    final done = pr.drain(pr.pumpOf(u));
    await until(() => streamRuns() == 2);
    pr.w.playthroughs.lookup(pr.w.key(u))!.end();
    final got = await done;
    expect(got.cut, isTrue);
    expect(pr.w.failureOf(u), isNull);
    expect(pr.w.cuts, isEmpty);
    expect(pr.w.runner.cancelled, hasLength(1));
    final requests = pr.w.fixture.requests.length;
    // reuse-ok: test-real-sleep: negative-wait: no new upstream request may follow the cancelled refresh; the check follows
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(pr.w.fixture.requests.length, requests);
  });
}
