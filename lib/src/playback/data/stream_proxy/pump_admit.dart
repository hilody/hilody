part of 'pump_source.dart';

/// What a body checks before every upstream request: it is still wanted, it
/// has time left, the lock and drop checks pass, and an answer near its
/// expiry is renewed in the background.
extension PumpAdmit on PumpSource {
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
    final servable = await deadline.within(_hub.canServe(_p.url));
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
    _p.refreshEarly(_hub.clock.now());
    return null;
  }
}
