import 'dart:async';

import 'package:logging/logging.dart';

import '../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import 'network_wake.dart';
import 'proxy_limits.dart';

final _log = Logger('online.proxy');

/// The backoff wait between two tries of one body (or of one HLS reload).
///
/// The network state only ever ends a wait early; it never fails a try and
/// never makes a wait longer. Without a [wake], or when the platform sends no
/// event, every wait is exactly the backoff schedule.
///
/// One up buys one extra try, at most [ProxyLimits.wakeTries] per incident,
/// and only inside a wait longer than [ProxyLimits.wakeMinWait]. A wait ended
/// early keeps its old due time: if the extra try fails, the next wait is
/// only the rest of the old one, so no later try moves. The one exception is
/// an extra try that hangs: it runs past the old due time and the next try
/// starts after it ends.
class ReconnectWait {
  ReconnectWait({
    required this.limits,
    required this.clock,
    this.wake,
    this.onExtra,
  }) : _seen = wake?.ups ?? 0;

  final ProxyLimits limits;
  final OpenClock clock;
  final NetworkWake? wake;

  /// Called when a wait ended early, before the extra try starts.
  final void Function()? onExtra;

  int _attempt = 0;
  DateTime? _due;
  int _extras = 0;
  int _seen;
  bool _stopped = false;
  Timer? _timer;
  void Function()? _unlisten;
  Completer<void>? _sleeping;

  /// The backoff step reached in this incident (1 for the first wait).
  int get attempt => _attempt;

  /// How long the planned wait lasts from now. It sets the due time on the
  /// first call; calling it again does not advance the schedule.
  Duration next() {
    final due = _due;
    if (due == null) {
      final d = limits.reconnectWait(++_attempt);
      _due = clock.now().add(d);
      return d;
    }
    final rest = due.difference(clock.now());
    if (rest.isNegative) return Duration.zero;
    // A clock that stepped back must not stretch the wait past its step.
    final step = limits.reconnectWait(_attempt);
    return rest > step ? step : rest;
  }

  /// Waits the planned time, or [left] when that is shorter. True when an
  /// up ended it early (an extra try follows); false after a normal end or
  /// [stop].
  Future<bool> wait(Duration left) async {
    if (_stopped) return false;
    final planned = next();
    final d = planned < left ? planned : left;
    final w = wake;
    final canWake =
        w != null && d > limits.wakeMinWait && _extras < limits.wakeTries;
    // An up during the failed try: the link may be back, do not sleep.
    if (canWake && w.ups != _seen) return _woke();
    if (d > Duration.zero) {
      final c = _sleeping = Completer<void>();
      var early = false;
      _timer = clock.timer(d, () {
        if (!c.isCompleted) c.complete();
      });
      if (canWake) {
        _unlisten = w.listen(() {
          if (c.isCompleted) return;
          early = true;
          c.complete();
        });
      }
      try {
        await c.future;
      } finally {
        _release();
      }
      if (_stopped) return false;
      if (early) return _woke();
    }
    _due = null;
    _seen = w?.ups ?? 0;
    return false;
  }

  bool _woke() {
    _extras++;
    _seen = wake?.ups ?? 0;
    _log.info('network back, extra try $_extras');
    onExtra?.call();
    return true;
  }

  /// Bytes went out: the next trouble is a new incident.
  void reset() {
    _attempt = 0;
    _due = null;
    _extras = 0;
    _seen = wake?.ups ?? 0;
  }

  /// Ends a sleeping wait at once and leaves no timer or listener behind.
  void stop() {
    _stopped = true;
    final s = _sleeping;
    _release();
    if (s != null && !s.isCompleted) s.complete();
  }

  void _release() {
    _timer?.cancel();
    _timer = null;
    _unlisten?.call();
    _unlisten = null;
    _sleeping = null;
  }
}
