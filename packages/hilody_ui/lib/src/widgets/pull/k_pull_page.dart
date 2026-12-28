import 'dart:math' as math;

import 'package:flutter/widgets.dart';

import 'k_pull_page_route.dart';

/// A pull-down route in a declarative navigator.
class KPullPage<T> extends Page<T> {
  const KPullPage({
    super.key,
    super.name,
    this.growsFrom,
    this.shrinksTo,
    required this.child,
  });

  final Widget child;

  /// See [KPullPageRoute.growsFrom]; only the value of the pushed page counts.
  final KPullPlace? growsFrom;

  /// See [KPullPageRoute.shrinksTo]; only that of the pushed page counts.
  final KPullPlace? Function()? shrinksTo;

  @override
  Route<T> createRoute(BuildContext context) => _KPullPageRoute<T>(this);
}

class _KPullPageRoute<T> extends KPullPageRoute<T> {
  _KPullPageRoute(KPullPage<T> page)
    : super(
        settings: page,
        growsFrom: page.growsFrom,
        shrinksTo: page.shrinksTo,
      );

  // A new page with the same key replaces settings on the existing route.
  @override
  Widget buildContent(BuildContext context) => (settings as KPullPage<T>).child;

  @override
  Simulation? createSimulation({required bool forward}) {
    final way = super.createSimulation(forward: forward);
    return way == null || !forward ? way : _FromFirstFrame(way);
  }
}

/// Counts the time up to the second frame as one frame. The first one builds
/// the page: a page that takes long would else skip the start of its way.
class _FromFirstFrame extends Simulation {
  _FromFirstFrame(this._way);

  static const _oneFrame = 1 / 60;

  final Simulation _way;
  double? _late;

  double _at(double time) {
    if (time <= 0) return 0;
    return time - (_late ??= math.max(0, time - _oneFrame));
  }

  @override
  double x(double time) => _way.x(_at(time));

  @override
  double dx(double time) => _way.dx(_at(time));

  @override
  bool isDone(double time) => _way.isDone(_at(time));
}
