import 'dart:async';

import 'package:logging/logging.dart';

import '../../../playback/data/remote_open_coordinator.dart'
    show OpenClock, SystemOpenClock;
import '../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../playback/data/stream_proxy/proxy_refusal.dart';

final _log = Logger('online.proxy');

enum GateAnswer { locked, free, unknown }

/// Free / Pro lock answers over `StreamingGate.lockedIds()`. The proxy has no
/// rule of its own: the locked set is whatever [_lockedIds] returns.
///
/// One call is in flight at a time and every caller shares it. A result is
/// reused for [ProxyLimits.gateReuse] at most, so nothing here outlives a
/// change of plan or preference by more than a second. A call that throws or
/// takes [ProxyLimits.gateTimeout] is [GateAnswer.unknown]: callers fail
/// closed.
///
/// A failed or timed-out call is kept for the same reuse window: a back-off,
/// so a broken check is not repeated for every caller.
class LockGate {
  LockGate(
    this._lockedIds, {
    this.clock = const SystemOpenClock(),
    this.limits = const ProxyLimits(),
  });

  final Future<Set<String>> Function() _lockedIds;
  final OpenClock clock;
  final ProxyLimits limits;

  Set<String>? _set;
  DateTime? _at;
  Future<void>? _flight;
  void Function(Set<String>?)? _finishFlight;
  var _closed = false;

  /// The answer for [installId], from a call made now or one at most
  /// [ProxyLimits.gateReuse] old.
  Future<GateAnswer> locked(String installId) async {
    if (_closed) return GateAnswer.unknown;
    if (!_isFresh) await (_flight ??= _call());
    return _answer(installId);
  }

  /// The answer from a result at most one reuse window old, else unknown.
  /// Never starts a call.
  GateAnswer recent(String installId) =>
      _isFresh ? _answer(installId) : GateAnswer.unknown;

  bool get _isFresh {
    final at = _at;
    return at != null && clock.now().difference(at) < limits.gateReuse;
  }

  GateAnswer _answer(String installId) {
    final set = _set;
    if (set == null) return GateAnswer.unknown;
    return set.contains(installId) ? GateAnswer.locked : GateAnswer.free;
  }

  Future<void> _call() {
    final done = Completer<void>();
    late final Timer timer;
    void finish(Set<String>? result) {
      if (done.isCompleted) return;
      timer.cancel();
      _set = result;
      _at = clock.now();
      _flight = null;
      _finishFlight = null;
      done.complete();
    }

    _finishFlight = finish;
    timer = clock.timer(limits.gateTimeout, () => finish(null));
    Future<Set<String>>.sync(_lockedIds).then(
      (set) => finish(Set.unmodifiable(set)),
      onError: (Object e) {
        _log.warning('The lock check failed (${e.runtimeType})');
        finish(null);
      },
    );
    return done.future;
  }

  /// Ends a call in flight (its callers get unknown) and refuses new ones.
  void close() {
    _closed = true;
    _finishFlight?.call(null);
  }
}

/// Why the lock gate's [answer] refuses; null when the source is free.
ProxyRefusal? gateRefusal(GateAnswer answer) => switch (answer) {
  GateAnswer.free => null,
  GateAnswer.locked => ProxyRefusal.proLocked,
  GateAnswer.unknown => ProxyRefusal.gateUnavailable,
};
