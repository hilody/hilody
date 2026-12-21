import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// The location on top of the router above [context]: a page opened with
/// `push` counts (its own location), not the page underneath. Null without a
/// router or while it has no match.
///
/// `RouteMatchList.uri` ignores pushed pages, so the top match decides.
Uri? routerTopLocation(BuildContext context) {
  final config = GoRouter.maybeOf(context)?.routerDelegate.currentConfiguration;
  if (config == null || config.isEmpty) return null;
  final top = config.last;
  // reuse-ok: router-top-location: routerTopLocation itself
  return top is ImperativeRouteMatch ? top.matches.uri : config.uri;
}

/// The location and `extra` of the page just below the first page whose
/// matched path is [abovePath] (the page that opened over it): a pushed page
/// keeps its own, a page reached with `go` is the router's base. Null when
/// [abovePath] is not in the stack or is its first page.
///
/// Matches are searched at the top level of the stack, a shell stands for the
/// page inside it.
({String location, Object? extra})? routerLocationBelow(
  GoRouter router,
  String abovePath,
) {
  final config = router.routerDelegate.currentConfiguration;
  final above = config.matches.indexWhere(
    (m) => m.matchedLocation == abovePath,
  );
  if (above <= 0) return null;
  var below = config.matches[above - 1];
  while (below is ShellRouteMatch && below.matches.isNotEmpty) {
    below = below.matches.last;
  }
  // reuse-ok: router-top-location: routerTopLocation itself
  return below is ImperativeRouteMatch
      ? (location: below.matches.uri.toString(), extra: below.matches.extra)
      : (location: config.uri.toString(), extra: config.extra);
}

/// Returning true on the first route inspects the navigator without popping.
Route<dynamic>? topRouteOf(NavigatorState navigator) {
  Route<dynamic>? top;
  navigator.popUntil((route) {
    top = route;
    return true;
  });
  return top;
}
