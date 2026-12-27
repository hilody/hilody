import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

/// The top route of [navigator]; nothing is popped.
Route<dynamic>? topRouteOf(NavigatorState navigator) {
  Route<dynamic>? top;
  navigator.popUntil((route) {
    top = route;
    return true;
  });
  return top;
}

/// Closes the routes of the root [navigator] one at a time, each with its own
/// say, until [reached] accepts the one on top. A page that asks first (an
/// unsaved edit) is waited for; false when the user stays on it.
Future<bool> popRootUntil(
  NavigatorState navigator,
  bool Function(Route<dynamic> top) reached,
) async {
  while (navigator.mounted) {
    final top = topRouteOf(navigator);
    if (top == null) return false;
    if (reached(top)) return true;
    if (top.isFirst || !await navigator.maybePop()) return false;
    if (top.isActive && !await _letGo(navigator, top)) return false;
  }
  return false;
}

/// Whether [route], which did not close at once, closes after what it asks.
Future<bool> _letGo(NavigatorState navigator, Route<dynamic> route) async {
  final asking = topRouteOf(navigator);
  if (asking == route || asking is! PopupRoute) return false;
  await asking.popped;
  // The page closes itself once it has the answer.
  await WidgetsBinding.instance.endOfFrame;
  return !route.isActive;
}

/// Leaves every page over the shell, so that a shell page may be opened: one
/// pushed while another page covers the shell breaks the navigator.
Future<bool> leaveRootPages(NavigatorState navigator) async {
  // What the caller has already asked the router for is applied first.
  await WidgetsBinding.instance.endOfFrame;
  return popRootUntil(navigator, (top) => top.isFirst);
}

/// Runs [open], which shows a page of the shell, leaving first whatever
/// covers the shell.
void fromShell(GoRouter router, VoidCallback open) {
  final navigator = router.routerDelegate.navigatorKey.currentState;
  if (navigator == null || (topRouteOf(navigator)?.isFirst ?? true)) {
    open();
    return;
  }
  unawaited(
    leaveRootPages(navigator).then((left) {
      if (left) open();
    }),
  );
}
