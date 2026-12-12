import 'dart:math' as math;

import 'proxy_limits.dart';

/// What the response sees when a body is cut: it ends short of its
/// `content-length`.
class BodyCut implements Exception {
  const BodyCut();

  @override
  String toString() => 'BodyCut';
}

/// Upstream requests one body may make, from the range it serves; a seek is
/// a new body with a new budget. Never less than the whole-file budget.
int bodyBudget(ProxyLimits l, int total, int length) {
  final own = 2 * ((length + l.chunkBytes - 1) ~/ l.chunkBytes) + 8;
  return math.max(own, l.requestBudget(total));
}

/// The requests a body may still make. It counts the requests since the last
/// progress: a long stream with a flaky host keeps going, one that never
/// progresses is bounded.
class RequestBudget {
  RequestBudget(this._size) : _left = _size;

  final int _size;
  int _left;
  bool _spent = false;

  /// Takes one request; false (and [spent]) when none is left.
  bool take() {
    if (_left-- > 0) return true;
    _spent = true;
    return false;
  }

  /// Adds [n] requests: an extra try started by a network event must not be
  /// paid from the allowance the normal schedule already needs.
  void grant(int n) => _left += n;

  /// Whether a request was refused since the last [refill].
  bool get spent => _spent;

  void refill() {
    _left = _size;
    _spent = false;
  }
}
