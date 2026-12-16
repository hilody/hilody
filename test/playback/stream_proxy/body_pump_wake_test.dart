import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';

import '../support/manual_open_clock.dart';
import '../../support/async_settle.dart';
import '../../online/proxy/support/pump_harness.dart';
import '../../online/proxy/support/rig_checks.dart';
import '../../online/proxy/support/scripted_network_cost.dart';
import '../../online/proxy/support/sniff_bytes.dart';

/// Production waits and silence deadline on a manual clock; sizes small.
const _limits = ProxyLimits(
  chunkBytes: 4096,
  readBytes: 1024,
  markerScan: 1024,
  maxTagBytes: 2048,
  minChunkProgress: 1024,
  stall: Duration(seconds: 15),
  chunkHeadDeadline: Duration(seconds: 15),
  headKeep: Duration(minutes: 5),
  gateReuse: Duration.zero,
);

SocketException _noRoute() => SocketException('x', osError: OSError('x', 101));

void main() {
  final pr = PumpHarness();
  final logs = RigLogs();
  late ScriptedCost cost;

  setUp(() async {
    logs.start();
    cost = ScriptedCost();
    await pr.start(
      data: mp3Stream(4000),
      limits: _limits,
      clock: ManualOpenClock(),
      cost: cost,
    );
  });
  tearDown(() async {
    await pr.close();
    await logs.stopAndCheckToken(pr.w.token.value);
  });

  int reconnectLines() =>
      logs.messages.where((m) => m.startsWith('reconnect ')).length;

  /// Drains the body while the clock moves by 100 ms; [ups] are the times a
  /// network event comes. Returns the time of every upstream try and whether
  /// the body was cut.
  Future<({List<double> tries, bool cut, Duration end})> run(
    Uri u,
    int Function() count, {
    List<double> ups = const [],
    Duration limit = const Duration(seconds: 60),
    void Function(double at)? onTry,
  }) async {
    final clock = pr.w.manual;
    final t0 = clock.now();
    Duration at() => clock.now().difference(t0);
    bool? cut;
    unawaited(pr.drain(pr.pumpOf(u)).then((d) => cut = d.cut));
    final tries = <double>[];
    final upAt = [
      for (final x in ups) Duration(milliseconds: (x * 1000).round()),
    ];
    var next = 0;
    var seen = count();
    int clockTimers() => clock.pendingTimers;

    /// A timer ended (a wait ran out or was woken): the try that follows
    /// answers with its next reconnect line, or the body ends.
    Future<void> afterTimerEnded(int linesBefore) => until(
      () => cut != null || reconnectLines() > linesBefore,
      what: 'the next try to fail',
    );

    void note() {
      while (count() > seen) {
        tries.add(at().inMilliseconds / 1000);
        seen++;
        onTry?.call(tries.last);
      }
    }

    // The first try runs on real I/O before anything sleeps.
    await until(
      () => cut != null || reconnectLines() > 0,
      what: 'the first try to fail',
    );
    note();
    while (cut == null && at() < limit) {
      while (next < upAt.length && upAt[next] <= at()) {
        final lines = reconnectLines();
        final timers = clockTimers();
        cost.emit(NetworkCostLevel.unmetered);
        next++;
        await pumpEventQueue();
        if (clockTimers() < timers) await afterTimerEnded(lines);
        note();
      }
      final lines = reconnectLines();
      final timers = clockTimers();
      clock.advance(const Duration(milliseconds: 100));
      if (clockTimers() < timers) await afterTimerEnded(lines);
      note();
    }
    await until(() => cut != null, what: 'the body to end');
    note();
    return (tries: tries, cut: cut!, end: at());
  }

  /// A body that meets a dead network for 40 s. One chunk after the head:
  /// 12 requests in all (`requestBudget`).
  Future<({List<double> tries, bool cut, Duration end})> dead(
    List<double> ups,
  ) async {
    final u = await pr.opened();
    pr.w.dialer.dialError = _noRoute();
    return run(u, () => pr.w.dialer.refused, ups: ups);
  }

  test('no event: 12 tries, cut at 39.5 s when the budget is spent', () async {
    final r = await dead([]);
    expect(r.cut, isTrue);
    expect(r.tries, [
      0,
      0.5,
      1.5,
      3.5,
      7.5,
      11.5,
      15.5,
      19.5,
      23.5,
      27.5,
      31.5,
      35.5,
    ]);
    expect(r.end, const Duration(milliseconds: 39500));
  });

  test('ups at 2, 12 and 20 s: 16 tries, cut at 40 s, not early', () async {
    final r = await dead([2, 12, 20]);
    expect(r.cut, isTrue);
    expect(r.tries, [
      0, 0.5, 1.5, 2, 3.5, 7.5, 11.5, 12, 15.5, 19.5, 20, 23.5, //
      27.5, 31.5, 35.5, 39.5,
    ]);
    expect(r.end, const Duration(seconds: 40));
  });

  test(
    'start lost keeps its moment: 3.5 s, not the extra try at 3.2 s',
    () async {
      final u = await pr.opened();
      pr.w.dialer.dialError = _noRoute();
      final lost = <(double, bool)>[];
      final r = await run(
        u,
        () => pr.w.dialer.refused,
        ups: [3.2],
        onTry: (at) => lost.add((at, pr.w.startLost(u) != null)),
      );
      expect(r.tries.take(5), [0, 0.5, 1.5, 3.2, 3.5]);
      expect(lost.take(5), [
        (0, false),
        (0.5, false),
        (1.5, false),
        (3.2, false),
        (3.5, true),
      ]);
    },
  );

  group('a source that redirects, so each try costs two requests', () {
    Future<({List<double> tries, bool cut, Duration end})> redirected(
      List<double> ups,
    ) async {
      final u = await pr.opened();
      pr.w.fixture.redirect('/a.mp3', 'https://nocert.example.test/dead');
      return run(u, () => pr.w.fixture.requests.length, ups: ups);
    }

    test('no event: cut at 15.5 s', () async {
      final r = await redirected([]);
      expect(r.cut, isTrue);
      expect(r.tries, [0, 0.5, 1.5, 3.5, 7.5, 11.5]);
      expect(r.end, const Duration(milliseconds: 15500));
    });

    test('ups at 2, 12 and 20 s: each extra try is paid for', () async {
      final r = await redirected([2, 12, 20]);
      expect(r.cut, isTrue);
      expect(r.tries, [
        0,
        0.5,
        1.5,
        2,
        3.5,
        7.5,
        11.5,
        12,
        15.5,
        19.5,
        20,
        23.5,
      ]);
      expect(r.end, const Duration(milliseconds: 27500));
    });
  });
}
