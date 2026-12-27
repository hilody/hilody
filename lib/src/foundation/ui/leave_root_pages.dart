import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:logging/logging.dart';

final _log = Logger('leaveRootPages');

/// The top route of [navigator]; nothing is popped.
Route<dynamic>? topRouteOf(NavigatorState navigator) {
  Route<dynamic>? top;
  // Returning true on the first route looks without popping.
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

/// Whether [route], which did not close at once, is worth another step.
Future<bool> _letGo(NavigatorState navigator, Route<dynamic> route) async {
  final asking = topRouteOf(navigator);
  if (asking == route) {
    // It may have taken that Back for itself (the chat's history) and be free
    // to close now.
    await WidgetsBinding.instance.endOfFrame;
    return route.isCurrent && route.popDisposition == RoutePopDisposition.pop;
  }
  if (asking is! PopupRoute) return false;
  await asking.popped;
  // The page closes itself once it has the answer.
  await WidgetsBinding.instance.endOfFrame;
  return !route.isActive;
}

final _leaving = Expando<Future<bool>>();

/// Leaves every page over the shell, so that a shell page may be opened: one
/// pushed while another page covers the shell breaks the navigator. A call
/// made while one is on its way shares its answer: a second round would answer
/// the first one's question.
Future<bool> leaveRootPages(NavigatorState navigator) =>
    _leaving[navigator] ??= _leave(navigator).whenComplete(() {
      _leaving[navigator] = null;
    });

Future<bool> _leave(NavigatorState navigator) async {
  // What the caller has already asked the router for is applied first.
  await WidgetsBinding.instance.endOfFrame;
  return popRootUntil(navigator, (top) => top.isFirst);
}

/// Runs [open], which shows a page of the shell, leaving first whatever
/// covers the shell; not at all when the user stays on one of those pages.
void fromShell(GoRouter router, VoidCallback open) {
  final navigator = router.routerDelegate.navigatorKey.currentState;
  if (navigator == null || (topRouteOf(navigator)?.isFirst ?? true)) {
    open();
    return;
  }
  _whenLeft(leaveRootPages(navigator), open);
}

void _whenLeft(Future<bool> leaving, VoidCallback then) {
  unawaited(
    leaving.then(
      (left) {
        if (left) then();
      },
      onError: (Object error, StackTrace stack) {
        _log.warning('leaving the pages over the shell failed', error, stack);
      },
    ),
  );
}

/// A `beforeNavigate` that has pages to leave first. It answers false when one
/// of them refused to close: nothing is navigated then.
typedef LeavePages = Future<bool> Function();

/// Runs [before], then [navigate]. A [LeavePages] is waited for and obeyed.
void navigateAfter(VoidCallback? before, VoidCallback navigate) {
  if (before is LeavePages) {
    _whenLeft(before(), navigate);
    return;
  }
  before?.call();
  navigate();
}

/// [first], then [then], as one `beforeNavigate` that keeps the answer of a
/// [LeavePages].
VoidCallback beforeBoth(VoidCallback first, VoidCallback? then) {
  if (then is LeavePages) {
    Future<bool> both() {
      first();
      return then();
    }

    return both;
  }
  return () {
    first();
    then?.call();
  };
}
