import 'dart:async';

import 'package:kanaru/src/playback/data/remote_open_coordinator.dart';

/// A clock the test advances by hand: timers fire in order, nothing waits.
class ManualOpenClock implements OpenClock {
  DateTime _now = DateTime.utc(2026, 11, 28);
  final _timers = <_ManualTimer>[];

  @override
  DateTime now() => _now;

  @override
  Timer timer(Duration delay, void Function() callback) {
    final t = _ManualTimer(_now.add(delay), callback);
    _timers.add(t);
    return t;
  }

  /// Timers that are scheduled and not cancelled or fired.
  int get pendingTimers => _timers.where((t) => t.isActive).length;

  void advance(Duration d) {
    final target = _now.add(d);
    while (true) {
      final due = _timers.where((t) => t.isActive && !t.due.isAfter(target));
      if (due.isEmpty) break;
      final t = due.reduce((a, b) => a.due.isBefore(b.due) ? a : b);
      _now = t.due;
      t.fire();
    }
    _now = target;
  }
}

class _ManualTimer implements Timer {
  _ManualTimer(this.due, this._cb);

  final DateTime due;
  final void Function() _cb;
  bool _active = true;

  void fire() {
    _active = false;
    _cb();
  }

  @override
  void cancel() => _active = false;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}
