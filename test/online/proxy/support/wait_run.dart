import 'dart:async';

import 'package:flutter_test/flutter_test.dart' show pumpEventQueue;
import 'package:kanaru/src/playback/data/stream_proxy/network_wake.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:kanaru/src/playback/data/stream_proxy/reconnect_wait.dart';
import 'package:kanaru/src/platform/domain/network_cost.dart';

import '../../../playback/support/manual_open_clock.dart';
import 'scripted_network_cost.dart';

const waitLimits = ProxyLimits();
const waitStep = Duration(milliseconds: 50);
const waitUp = NetworkCostLevel.unmetered;

Duration secs(double s) => Duration(milliseconds: (s * 1000).round());

/// A body that fails at once, waits through [ReconnectWait] and tries again,
/// driven on a manual clock. [ups] are the times an event comes (the clock
/// stops there first), [linkAt] the time from which a try works. [tryTakes]
/// is how long a failing try lasts. Returns the start time of every try.
class WaitRun {
  WaitRun({
    List<double> ups = const [],
    this.linkAt,
    this.limit = const Duration(seconds: 12),
    this.tryTakes,
    bool withWake = true,
    this.syncUps = false,
  }) : cost = ScriptedCost(sync: syncUps),
       waitUps = [for (final u in ups) secs(u)] {
    wake = withWake ? NetworkWake(cost) : null;
    wait = ReconnectWait(
      limits: waitLimits,
      clock: clock,
      wake: wake,
      onExtra: () => extras++,
    );
  }

  final ScriptedCost cost;
  final bool syncUps;
  final List<Duration> waitUps;
  final Duration? linkAt;
  final Duration limit;
  final Duration Function(int index)? tryTakes;
  final clock = ManualOpenClock();
  late final NetworkWake? wake;
  late final ReconnectWait wait;
  final tries = <Duration>[];
  var extras = 0;
  var done = false;
  late final DateTime _start = clock.now();

  Duration get elapsed => clock.now().difference(_start);

  Future<void> _body() async {
    while (elapsed < limit) {
      tries.add(elapsed);
      if (linkAt != null && elapsed >= linkAt!) break;
      final takes = tryTakes?.call(tries.length - 1) ?? Duration.zero;
      if (takes > Duration.zero) {
        final c = Completer<void>();
        clock.timer(takes, c.complete);
        await c.future;
      }
      if (elapsed >= limit) break;
      await wait.wait(limit - elapsed);
    }
    done = true;
  }

  var _next = 0;
  var _started = false;

  /// Steps the clock until [until] (or the body is done); an up is emitted
  /// when its time is reached.
  Future<void> advanceTo(Duration until) async {
    if (!_started) {
      _started = true;
      unawaited(_body());
    }
    while (!done && elapsed < until) {
      await pumpEventQueue();
      while (_next < waitUps.length && waitUps[_next] <= elapsed) {
        cost.emit(waitUp);
        _next++;
        await pumpEventQueue();
      }
      clock.advance(waitStep);
    }
    await pumpEventQueue();
  }

  Future<void> run() => advanceTo(limit + const Duration(seconds: 1));

  List<double> get times => [for (final t in tries) t.inMilliseconds / 1000];
}
