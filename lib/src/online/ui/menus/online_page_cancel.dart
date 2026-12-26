import 'dart:async';

import 'package:flutter/widgets.dart';

// reuse-ok: ui-no-data: RunCancel, cancelled when the route pops
import '../../../plugins/data/run/run_cancel.dart';

/// The route the page under [context] sits on, read without registering a
/// dependency (so the row does not rebuild when routes change): the
/// navigator's top route right now, which is that page while its menu is not
/// yet open. Null when the top is not a modal route.
ModalRoute<Object?>? pageRouteOf(BuildContext context) {
  final navigator = Navigator.maybeOf(context);
  if (navigator == null) return null;
  Route<dynamic>? top;
  // The predicate accepts the first route it sees, so nothing is popped.
  navigator.popUntil((route) {
    top = route;
    return true;
  });
  final route = top;
  return route is ModalRoute<Object?> ? route : null;
}

/// A cancel token that fires when [route] (see [pageRouteOf]) is popped, so a
/// run started from a menu does not outlive its page. Make it when the run
/// starts, not when the menu opens: nothing is held for menus that start
/// nothing. A null route (a page that is not a route of its own, such as a
/// tab) never fires it.
RunCancel cancelOnRoutePop(ModalRoute<Object?>? route) {
  final cancel = RunCancel();
  if (route != null) unawaited(route.popped.then((_) => cancel.cancel()));
  return cancel;
}
