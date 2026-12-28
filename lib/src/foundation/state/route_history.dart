import 'package:flutter/widgets.dart';

/// Keeps the routes of every navigator it is told about, bottom first, so a
/// route can ask what lies anywhere above it: the navigator only says what is
/// on top.
///
/// The order holds for routes that come one at a time. The navigator reports
/// those added in one update top first: put over routes already kept, the
/// upper one lands at the bottom. Routes of a navigator that is gone stay, as
/// it reports no removal.
mixin RouteHistory on NavigatorObserver {
  final _routes = <Route<dynamic>>[];

  /// The routes of the same navigator above [route], nearest first.
  Iterable<Route<dynamic>> routesAbove(Route<dynamic> route) {
    final at = _routes.indexOf(route);
    if (at < 0) return const [];
    return _routes.skip(at + 1).where((r) => r.navigator == route.navigator);
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    // Not always on top: a page may be put in under pushed routes.
    _routes.insert(
      previousRoute == null ? 0 : _routes.indexOf(previousRoute) + 1,
      route,
    );
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.remove(route);

  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _routes.remove(route);

  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    final at = oldRoute == null ? -1 : _routes.indexOf(oldRoute);
    if (at >= 0) _routes.removeAt(at);
    if (newRoute != null) {
      _routes.insert(at >= 0 ? at : _routes.length, newRoute);
    }
  }
}
