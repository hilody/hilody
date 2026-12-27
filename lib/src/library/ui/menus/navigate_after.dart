import 'dart:async';

import 'package:flutter/widgets.dart';

/// A `beforeNavigate` that has pages to leave first. It answers false when one
/// of them refused to close: nothing is navigated then.
typedef LeavePages = Future<bool> Function();

/// Runs [before], then [navigate]. A [LeavePages] is waited for and obeyed.
void navigateAfter(VoidCallback? before, VoidCallback navigate) {
  if (before is LeavePages) {
    unawaited(
      before().then((left) {
        if (left) navigate();
      }),
    );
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
