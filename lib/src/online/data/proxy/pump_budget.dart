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
