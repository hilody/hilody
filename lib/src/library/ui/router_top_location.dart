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
