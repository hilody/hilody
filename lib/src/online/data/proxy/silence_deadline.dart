import 'dart:async';

import 'body_pace.dart';

/// The one silence deadline of a body: it may go [demandBudget] without a
/// byte, counted from the last byte sent (or the start of the body) or from
/// the last resume of a paused client, whichever is later. Every wait of the
/// body (a read, the gate, a chunk head, a backoff, a refresh) is capped by
/// what is [left], so a stuck upstream is cut and recorded before the
/// client's own timeout closes the socket.
class SilenceDeadline {
  SilenceDeadline(this._pace);

  final BodyPace _pace;

  /// Where the budget is counted from.
  DateTime get basis {
    final last = _pace.lastByteAt ?? _pace.bodyStart;
    final resumed = _pace.resumedAt;
    return resumed != null && resumed.isAfter(last) ? resumed : last;
  }

  /// The moment the body is cut if no byte went out.
  DateTime get at => basis.add(_pace.hub.limits.demandBudget);

  /// Time left. A paused client is not a silence: the full budget.
  Duration left() => _pace.isPaused
      ? _pace.hub.limits.demandBudget
      : at.difference(_pace.hub.clock.now());

  /// [d], but never more than what is left (and never negative).
  Duration cap(Duration d) {
    final l = left();
    final c = d < l ? d : l;
    return c.isNegative ? Duration.zero : c;
  }

  /// The result of [work], or null when the deadline passes first. The timer
  /// is cancelled as soon as [work] ends.
  Future<T?> within<T>(Future<T> work) {
    final out = Completer<T?>();
    final timer = _pace.hub.clock.timer(cap(left()), () {
      if (!out.isCompleted) out.complete(null);
    });
    work.then(
      (v) {
        timer.cancel();
        if (!out.isCompleted) out.complete(v);
      },
      onError: (Object e, StackTrace st) {
        timer.cancel();
        if (!out.isCompleted) out.completeError(e, st);
      },
    );
    return out.future;
  }
}
