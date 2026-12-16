import 'package:flutter/widgets.dart';

/// One pop for a modal route, whatever asks to close it first (a button, the
/// scrim, a listener). When another route covers the modal, the close waits
/// until the modal is the current route again; the deferred pop re-checks
/// that the modal is still mounted and still current, so a Back that already
/// popped it never pops the page below.
mixin KModalCloseOnce<T extends StatefulWidget> on State<T> {
  bool _closing = false;
  bool _closeWhenCurrent = false;

  /// A close was requested (or done).
  bool get closing => _closing;

  /// Closes the modal. False when it is already closing or its route is gone
  /// (Esc, Back or the scrim got there first), so callers do not act twice.
  bool requestModalClose() {
    final route = ModalRoute.of(context);
    if (_closing || route == null || !route.isActive) return false;
    _closing = true;
    if (route.isCurrent) {
      _popNow();
    } else {
      _closeWhenCurrent = true;
    }
    return true;
  }

  /// Runs right before the pop (a modal freezes its view here).
  @protected
  void onModalClosing() {}

  void _popNow() {
    onModalClosing();
    Navigator.of(context).pop();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_closeWhenCurrent && (ModalRoute.of(context)?.isCurrent ?? false)) {
      _closeWhenCurrent = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && ModalRoute.of(context)?.isCurrent == true) _popNow();
      });
    }
  }
}
