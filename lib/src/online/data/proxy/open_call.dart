import 'dart:async';

import '../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import '../../../playback/data/stream_proxy/proxy_limits.dart';

/// One `openOptionsFor` call: its sequence number, its absolute open
/// deadline (a timer on the [OpenClock], started at entry) and whether the
/// engine abandoned it.
class OpenCall {
  OpenCall(this.seq, Future<void> abandoned, this._clock, ProxyLimits limits)
    : _startedAt = _clock.now(),
      _endsAt = _clock.now().add(limits.openDeadline) {
    _timer = _clock.timer(limits.openDeadline, () {
      expired = true;
      _expired.complete();
    });
    abandoned.then((_) => _abandon(), onError: (Object _) => _abandon());
  }

  final int seq;
  final OpenClock _clock;
  final DateTime _startedAt;
  final DateTime _endsAt;
  late final Timer _timer;
  final _gone = Completer<void>();
  final _expired = Completer<void>();

  bool abandoned = false;
  bool expired = false;

  /// Still counted in `Playthrough.waiters`.
  bool waiting = false;

  /// Counted in `Playthrough.refs`; set by the owner with its release.
  void Function()? onAbandoned;

  /// Time since the call began.
  Duration elapsed() => _clock.now().difference(_startedAt);

  /// Time left of the open deadline.
  Duration left() => _endsAt.difference(_clock.now());

  Future<void> get goneOrExpired => Future.any([_gone.future, _expired.future]);

  void _abandon() {
    if (abandoned) return;
    abandoned = true;
    _gone.complete();
    onAbandoned?.call();
  }

  /// Stops the deadline timer; the abandon listener stays.
  void dispose() => _timer.cancel();
}
