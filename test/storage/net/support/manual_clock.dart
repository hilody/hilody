import 'dart:async';

/// A clock and a timer factory that move only when the test says so.
class ManualClock {
  DateTime now = DateTime.utc(2026, 12, 1, 12);
  final _timers = <_ManualTimer>[];

  /// Timers that are still waiting.
  int get pending => _timers.where((t) => t.isActive).length;

  Timer timer(Duration delay, void Function() run) {
    final t = _ManualTimer(now.add(delay), run);
    _timers.add(t);
    return t;
  }

  /// Moves time forward and runs every timer that falls due, in order.
  void advance(Duration by) {
    final target = now.add(by);
    while (true) {
      final due = _timers.where((t) => t.isActive && !t.at.isAfter(target));
      if (due.isEmpty) break;
      final next = due.reduce((a, b) => a.at.isBefore(b.at) ? a : b);
      now = next.at.isAfter(now) ? next.at : now;
      next.fire();
    }
    now = target;
  }
}

class _ManualTimer implements Timer {
  _ManualTimer(this.at, this._run);

  final DateTime at;
  final void Function() _run;
  bool _active = true;

  void fire() {
    if (!_active) return;
    _active = false;
    _run();
  }

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;

  @override
  void cancel() => _active = false;
}
