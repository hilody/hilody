part of 'pump_source.dart';

/// What a body checks before every upstream request: it is still wanted, it
/// has time left, the lock and drop checks pass, and an answer near its
/// expiry is renewed in the background.
extension PumpAdmit on PumpSource {
  /// Starts a background refresh when the answer is near its expiry. The
  /// request goes on at once with the current answer.
  void refreshEarly() {
    final refresh = _p.refresh;
    final answer = _p.answer;
    final now = _hub.clock.now();
    // An answer past its expiry is renewed by the 403 it will get, urgent.
    if (refresh == null ||
        answer == null ||
        expired(answer, now) ||
        !earlyDue(_p.validUntil, now)) {
      return;
    }
    final limits = _hub.limits;
    unawaited(
      refresh
          .refresh(
            RefreshCause.early,
            deadline: now.add(limits.resolveDeadline + limits.refreshReserve),
          )
          .then(
            (r) =>
                _log.fine('refresh early ${r.runtimeType} (${_p.installId})'),
          ),
    );
  }

  /// Null when the body may make its next request; else why not ([Setback],
  /// or [AttemptOver] after a cut or when the body is over). A lock or a drop
  /// is recorded by the check itself.
  Future<Attempt?> admit() async {
    const over = AttemptOver();
    final gen0 = _p.answerGen;
    if (gone()) return over;
    if (deadline.left() <= Duration.zero) {
      return _setback(refusal(ProxyRefusal.timeout), gen0, transient: true);
    }
    final servable = await deadline.within(_hub.servableNow(_p.url));
    if (gone()) return over;
    if (servable == null) {
      return _setback(refusal(ProxyRefusal.timeout), gen0, transient: true);
    }
    if (!servable) {
      // Recorded already by the check, unless nothing was found wrong.
      final recorded = _hub.memory.of(_p.url);
      final known = recorded ?? _p.dead;
      cut(
        known ?? refusal(ProxyRefusal.gateUnavailable),
        record: recorded == null,
      );
      return over;
    }
    refreshEarly();
    return null;
  }
}
