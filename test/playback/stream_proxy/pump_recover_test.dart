import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/stream_proxy/attempt.dart';
import 'package:kanaru/src/playback/data/stream_proxy/body_pace.dart';
import 'package:kanaru/src/online/data/proxy/plugin_playthrough.dart';
import 'package:kanaru/src/online/data/proxy/playthroughs.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_refusal.dart';
import 'package:kanaru/src/playback/data/stream_proxy/pump_recover.dart';
import 'package:kanaru/src/online/data/proxy/remote_failure_map.dart';
import 'package:kanaru/src/playback/data/stream_proxy/silence_deadline.dart';
import 'package:kanaru/src/online/data/proxy/stream_refresh.dart';
import 'package:kanaru/src/online/domain/contract/stream_answer.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

import 'dart:typed_data';

import '../../online/proxy/support/proxy_world.dart';

class _Pace with BodyPace {
  _Pace(this.hub) {
    startPace();
  }

  @override
  final Playthroughs hub;

  @override
  bool stopped = false;

  @override
  void emit(Uint8List piece) {}
}

/// Answers `refresh` with the scripted results, in order.
class _FakeRefresh implements StreamRefresh {
  _FakeRefresh(this._p, this._results);

  final Playthrough _p;
  final List<RefreshResult> _results;
  final causes = <RefreshCause>[];

  @override
  Future<RefreshResult> refresh(
    RefreshCause cause, {
    required DateTime deadline,
  }) async {
    causes.add(cause);
    final r = _results.removeAt(0);
    if (r is Refreshed) _p.answerGen = r.gen;
    return r;
  }
}

final _answer = StreamAnswer(
  url: Uri.parse('https://stream.example.test/a.mp3'),
  mimeType: 'audio/mpeg',
  container: StreamContainer.mp3,
);

void main() {
  late ProxyWorld w;
  late _Pace pace;
  late Playthrough p;
  late PumpRecover recover;
  late DateTime start;
  final cuts = <RemoteFailure>[];

  setUp(() async {
    w = await ProxyWorld.start();
    cuts.clear();
    pace = _Pace(w.playthroughs);
    p = Playthrough(
      url: 'u',
      installId: w.installId,
      gen: w.gen,
      itemId: 'i',
      limits: w.limits,
      clock: w.manual,
      onCut: (_, _, _) {},
      onEnded: (_) {},
    )..answerGen = 1;
    recover = PumpRecover(
      hub: w.playthroughs,
      p: p,
      deadline: SilenceDeadline(pace),
      gone: () => pace.stopped,
      cut: (f, {bool record = true}) {
        cuts.add(f);
        pace.stopped = true;
      },
      pos: () => 0,
    );
    start = w.manual.now();
  });
  tearDown(() => w.close());

  RemoteFailure offline() =>
      plainFailure(RemoteFailureKind.offline, w.installId, 'S');

  RemoteFailure http(int status) => failureOfStatus(
    status,
    installId: w.installId,
    sourceName: 'S',
    now: w.manual.now(),
  );

  Setback setback(
    RemoteFailure f, {
    int gen = 1,
    bool spent = false,
    bool partial = false,
  }) => Setback(f, gen: gen, spent: spent, partial: partial);

  /// Runs [recover] over the attempts, moving the clock by [step] whenever
  /// the body waits, until it ends. Returns what `run` returned.
  Future<bool> drive(
    Future<Attempt> Function() attempt, {
    Duration step = const Duration(milliseconds: 250),
    int max = 400,
  }) async {
    bool? result;
    recover.run(attempt).then((v) => result = v);
    for (var i = 0; i < max && result == null; i++) {
      await pumpEventQueue();
      w.manual.advance(step);
    }
    await pumpEventQueue();
    return result!;
  }

  /// The body was cut when the silence deadline passed, not before.
  void expectCutAtDeadline() {
    const step = Duration(milliseconds: 250);
    final took = w.manual.now().difference(start);
    expect(took, greaterThanOrEqualTo(w.limits.demandBudget - step));
    expect(took, lessThanOrEqualTo(w.limits.demandBudget + step));
  }

  Future<Attempt> Function() script(List<Attempt> steps) =>
      () async => steps.isEmpty ? const AttemptDone() : steps.removeAt(0);

  group('reconnect', () {
    test('waits 0.5, 1, 2, 4, 4 s between tries', () async {
      final at = <Duration>[];
      var n = 0;
      recover.run(() async {
        at.add(w.manual.now().difference(start));
        return ++n > 5 ? const AttemptDone() : setback(offline());
      });
      for (var i = 0; i < 60; i++) {
        await pumpEventQueue();
        w.manual.advance(const Duration(milliseconds: 250));
      }
      expect(at, [
        Duration.zero,
        const Duration(milliseconds: 500),
        const Duration(milliseconds: 1500),
        const Duration(milliseconds: 3500),
        const Duration(milliseconds: 7500),
        const Duration(milliseconds: 11500),
      ]);
    });

    test('offline for 12 s and then fine is served with no record', () async {
      final ok = await drive(() async {
        return w.manual.now().difference(start) < const Duration(seconds: 12)
            ? setback(offline())
            : const AttemptDone();
      });
      expect(ok, isTrue);
      expect(cuts, isEmpty);
    });

    test('offline past the deadline is cut as offline within 40 s', () async {
      final ok = await drive(() async => setback(offline()));
      expect(ok, isFalse);
      expect(cuts.single.kind, RemoteFailureKind.offline);
      expectCutAtDeadline();
      expect(p.dead, isNull);
    });

    test(
      '0-byte reads that never end are cut as stall at the deadline',
      () async {
        final stall = w.playthroughs.refusalOf(p, ProxyRefusal.stall);
        final ok = await drive(
          () async => Setback(stall, gen: 1, transient: true),
        );
        expect(ok, isFalse);
        expect(cuts.single.code, 'stall');
        expectCutAtDeadline();
      },
    );

    test('5xx is retried; at the deadline the 5xx is the record', () async {
      final ok = await drive(() async => setback(http(503)));
      expect(ok, isFalse);
      expect(cuts.single.code, 'http-503');
      expect(p.dead, isNull);
    });

    test('progress starts the backoff over', () async {
      final at = <Duration>[];
      var n = 0;
      recover.run(() async {
        at.add(w.manual.now().difference(start));
        n++;
        if (n == 3) recover.progress();
        return n > 3 ? const AttemptDone() : setback(offline());
      });
      for (var i = 0; i < 30; i++) {
        await pumpEventQueue();
        w.manual.advance(const Duration(milliseconds: 250));
      }
      // 0, +0.5, +1, then the wait after the progress is 0.5 again.
      expect(at.map((d) => d.inMilliseconds), [0, 500, 1500, 2000]);
    });

    test('stop cancels the backoff timer', () async {
      recover.run(() async => setback(offline()));
      await pumpEventQueue();
      expect(w.manual.pendingTimers, 1);
      pace.stopped = true;
      recover.stop();
      await pumpEventQueue();
      expect(w.manual.pendingTimers, 0);
    });
  });

  group('not retried', () {
    test('429 is cut at once and does not kill the stream', () async {
      var tries = 0;
      final ok = await drive(() async {
        tries++;
        return setback(http(429));
      });
      expect(ok, isFalse);
      expect(tries, 1);
      expect(cuts.single.kind, RemoteFailureKind.rateLimited);
      expect(p.dead, isNull);
    });

    test('404 is cut at once and the stream is dead', () async {
      var tries = 0;
      await drive(() async {
        tries++;
        return setback(http(404));
      });
      expect(tries, 1);
      expect(cuts.single.code, 'http-404');
      expect(p.dead, same(cuts.single));
    });
  });

  group('partial failures', () {
    test('a cut one is recorded and the stream is not dead', () async {
      await drive(script([setback(http(404), partial: true)]));
      expect(cuts.single.code, 'http-404');
      expect(p.dead, isNull);
    });

    test('the same failure without partial kills the stream', () async {
      await drive(script([setback(http(404))]));
      expect(p.dead, same(cuts.single));
    });

    test('a bad answer is dead unless partial', () async {
      final bad = w.playthroughs.refusalOf(p, ProxyRefusal.badAnswer);
      await drive(script([setback(bad, partial: true)]));
      expect(cuts.single.code, 'bad-answer');
      expect(p.dead, isNull);
      cuts.clear();
      pace.stopped = false;
      await drive(script([setback(bad)]));
      expect(p.dead, isNotNull);
    });

    test('a spent budget is dead unless partial', () async {
      await drive(script([setback(http(404), spent: true, partial: true)]));
      expect(p.dead, isNull);
      cuts.clear();
      pace.stopped = false;
      await drive(script([setback(http(404), spent: true)]));
      expect(p.dead, isNotNull);
    });
  });

  group('forbidden', () {
    test('a 403 on an older answer reopens with no refresh', () async {
      final refresh = _FakeRefresh(p, []);
      p
        ..refresh = refresh
        ..answerGen = 2;
      final ok = await drive(script([setback(http(403), gen: 1)]));
      expect(ok, isTrue);
      expect(refresh.causes, isEmpty);
      expect(cuts, isEmpty);
    });

    test('a 403 on the current answer refreshes once and reopens', () async {
      final refresh = _FakeRefresh(p, [Refreshed(_answer, 2)]);
      p.refresh = refresh;
      final ok = await drive(script([setback(http(403))]));
      expect(ok, isTrue);
      expect(refresh.causes, [RefreshCause.forbidden]);
      expect(cuts, isEmpty);
    });

    test(
      'a second 403 after the refresh ends the track and kills it',
      () async {
        p.refresh = _FakeRefresh(p, [Refreshed(_answer, 2)]);
        final ok = await drive(
          script([setback(http(403)), setback(http(403), gen: 2)]),
        );
        expect(ok, isFalse);
        expect(cuts.single.code, 'http-403');
        expect(p.dead, same(cuts.single));
      },
    );

    test('a spent cap is the 403, dead', () async {
      p.refresh = _FakeRefresh(p, [
        const RefreshRefused(RefreshRefusal.capSpent),
      ]);
      await drive(script([setback(http(410))]));
      expect(cuts.single.code, 'http-410');
      expect(p.dead, isNotNull);
    });

    test('no time is a busy timeout, recorded, not dead', () async {
      p.refresh = _FakeRefresh(p, [
        const RefreshRefused(RefreshRefusal.noTime),
      ]);
      await drive(script([setback(http(403))]));
      expect(cuts.single.kind, RemoteFailureKind.busy);
      expect(cuts.single.code, 'timeout');
      expect(p.dead, isNull);
    });

    test('a failed refresh keeps its class and does not kill', () async {
      final limited = failureOfStatus(
        429,
        installId: w.installId,
        sourceName: 'S',
        now: w.manual.now(),
      );
      p.refresh = _FakeRefresh(p, [RefreshFailed(limited)]);
      await drive(script([setback(http(403))]));
      expect(cuts.single.kind, RemoteFailureKind.rateLimited);
      expect(p.dead, isNull);
    });

    test('a refresh that fails with size-changed retires the stream', () async {
      final changed = w.playthroughs.refusalOf(p, ProxyRefusal.sizeChanged);
      p.refresh = _FakeRefresh(p, [RefreshFailed(changed)]);
      await drive(script([setback(http(403))]));
      expect(cuts.single.kind, RemoteFailureKind.busy);
      expect(cuts.single.code, 'size-changed');
      expect(p.dead, same(cuts.single));
    });

    test('a refresh that fails with a 5xx is recorded, not dead', () async {
      p.refresh = _FakeRefresh(p, [RefreshFailed(http(503))]);
      await drive(script([setback(http(403))]));
      expect(cuts.single.code, 'http-503');
      expect(p.dead, isNull);
    });

    test('a refresh that fails with a 403 is dead', () async {
      p.refresh = _FakeRefresh(p, [RefreshFailed(http(403))]);
      await drive(script([setback(http(403))]));
      expect(cuts.single.code, 'http-403');
      expect(p.dead, same(cuts.single));
    });

    test('an ended playthrough records nothing', () async {
      p.refresh = _FakeRefresh(p, [const RefreshRefused(RefreshRefusal.ended)]);
      final ok = await drive(script([setback(http(403))]));
      expect(ok, isFalse);
      expect(cuts, isEmpty);
    });

    test('a refresh that was abandoned records nothing', () async {
      p.refresh = _FakeRefresh(p, [const RefreshAbandoned()]);
      expect(await drive(script([setback(http(403))])), isFalse);
      expect(cuts, isEmpty);
    });

    test('a stream another body killed is cut for this body too', () async {
      final dead = http(403);
      p.dead = dead;
      p.refresh = _FakeRefresh(p, [const RefreshRefused(RefreshRefusal.ended)]);
      expect(await drive(script([setback(http(403))])), isFalse);
      expect(cuts, [same(dead)]);
    });
  });

  group('size changed', () {
    final changed = ProxyRefusal.sizeChanged;

    test('without a refresh it is the track, dead', () async {
      await drive(script([setback(w.playthroughs.refusalOf(p, changed))]));
      expect(cuts.single.kind, RemoteFailureKind.track);
      expect(cuts.single.code, 'size-changed');
      expect(p.dead, isNotNull);
    });

    test('after a refresh it is busy and retires the stream', () async {
      p.answerGen = 2;
      await drive(
        script([setback(w.playthroughs.refusalOf(p, changed), gen: 2)]),
      );
      expect(cuts.single.kind, RemoteFailureKind.busy);
      expect(cuts.single.code, 'size-changed');
      // Retired, so the next open begins a new stream; the track is not bad.
      expect(p.dead, same(cuts.single));
    });
  });

  group('request budget', () {
    test('spent after a retry is the last transient class', () async {
      final ok = await drive(
        script([
          setback(offline()),
          setback(
            w.playthroughs.refusalOf(p, ProxyRefusal.badAnswer),
            spent: true,
          ),
        ]),
      );
      expect(ok, isFalse);
      expect(cuts.single.kind, RemoteFailureKind.offline);
      expect(p.dead, isNull);
    });

    test('spent with no retry is a bad answer, dead', () async {
      await drive(
        script([
          setback(
            w.playthroughs.refusalOf(p, ProxyRefusal.badAnswer),
            spent: true,
          ),
        ]),
      );
      expect(cuts.single.code, 'bad-answer');
      expect(p.dead, isNotNull);
    });

    test('progress forgets the earlier retries', () async {
      var n = 0;
      final ok = await drive(() async {
        n++;
        if (n == 1) return setback(offline());
        if (n == 2) {
          recover.progress();
          return setback(
            w.playthroughs.refusalOf(p, ProxyRefusal.badAnswer),
            spent: true,
          );
        }
        return const AttemptDone();
      });
      expect(ok, isFalse);
      expect(cuts.single.code, 'bad-answer');
    });
  });

  group('start lost', () {
    RemoteFailure unreachable() => plainFailure(
      RemoteFailureKind.offline,
      w.installId,
      'S',
      codeUnreachable,
    );

    /// Runs tries that fail with [failureAt] (by time since the first try)
    /// until 5 s; returns `p.startLost` as sampled at each of [at].
    Future<Map<int, bool>> sampled(
      RemoteFailure Function(Duration at) failureAt,
      List<int> at,
    ) async {
      final seen = <int, bool>{};
      for (final ms in at) {
        w.manual.timer(Duration(milliseconds: ms), () {
          seen[ms] = p.startLost;
        });
      }
      await drive(() async {
        final now = w.manual.now().difference(start);
        if (now.inMilliseconds >= 5000) return const AttemptDone();
        return setback(failureAt(now));
      });
      return seen;
    }

    test('every try unreachable: lost once the 3.5 s try failed', () async {
      final seen = await sampled((_) => unreachable(), [100, 3400, 3600]);
      expect(seen, {100: false, 3400: false, 3600: true});
      expect(cuts, isEmpty);
    });

    test('a refusal between two unreachable tries starts over', () async {
      final seen = await sampled(
        (at) => at.inMilliseconds == 1500 ? offline() : unreachable(),
        [3600],
      );
      expect(seen[3600], isFalse);
    });

    test('a timeout between two unreachable tries starts over', () async {
      final seen = await sampled(
        (at) => at.inMilliseconds == 1500 ? http(504) : unreachable(),
        [3600],
      );
      expect(seen[3600], isFalse);
    });

    test('a byte from upstream ends it for good', () {
      p
        ..noteUnreachable()
        ..noteFed();
      w.manual.advance(const Duration(seconds: 10));
      p.noteUnreachable();
      expect(p.startLost, isFalse);
    });

    test('a body from byte 0 of a fed stream counts again', () async {
      p.noteFed();
      p.bodyStarted(0);
      p.noteUnreachable();
      w.manual.advance(const Duration(seconds: 4));
      p.noteUnreachable();
      expect(p.startLost, isTrue);
    });

    test('a body from byte 0 of a stream not fed keeps its times', () {
      p.noteUnreachable();
      w.manual.advance(const Duration(seconds: 2));
      p.bodyStarted(0);
      w.manual.advance(const Duration(milliseconds: 1500));
      p.noteUnreachable();
      expect(p.startLost, isTrue);
    });

    test('a body from the middle never resets', () {
      p.noteFed();
      p.bodyStarted(5000);
      p.noteUnreachable();
      w.manual.advance(const Duration(seconds: 4));
      p.noteUnreachable();
      expect(p.startLost, isFalse);
    });
  });
}

extension on Playthroughs {
  /// The failure of [why] for [p]'s install.
  RemoteFailure refusalOf(Playthrough p, ProxyRefusal why) =>
      failureOfRefusal(why, installId: p.installId, sourceName: 'S');
}
