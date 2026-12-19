import 'package:flutter/widgets.dart';

/// One pop for a modal route, whatever asks to close it first (a button, the
/// scrim, a listener). When another route covers the modal, the close waits
/// until the modal is the current route again; if another cover arrives before
/// the deferred pop runs, the request stays pending and retries when uncovered.
/// When the route has already left, nothing pops the page below.
mixin KModalCloseOnce<T extends StatefulWidget> on State<T> {
  bool _closing = false;
  bool _closeWhenCurrent = false;
  bool _popScheduled = false;
  Object? _pendingResult;

  /// A close was requested (or done).
  bool get closing => _closing;

  /// Closes the modal with an optional [result]. False when it is already
  /// closing or its route is gone (Esc, Back or the scrim got there first), so
  /// callers do not act twice.
  bool requestModalClose([Object? result]) {
    if (!mounted || _closing) return false;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) return false;
    _closing = true;
    if (route.isCurrent) {
      _popNow(result);
    } else {
      _closeWhenCurrent = true;
      _pendingResult = result;
    }
    return true;
  }

  /// Runs right before the pop (a modal freezes its view here).
  @protected
  void onModalClosing() {}

  void _popNow(Object? result) {
    onModalClosing();
    Navigator.of(context).pop(result);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_closeWhenCurrent) return;
    final route = ModalRoute.of(context);
    if (route == null || !route.isActive) {
      _closeWhenCurrent = false;
      _pendingResult = null;
      return;
    }
    if (route.isCurrent && !_popScheduled) {
      _popScheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _popScheduled = false;
        if (!mounted || !_closeWhenCurrent) return;
        final current = ModalRoute.of(context);
        if (current == null || !current.isActive) {
          _closeWhenCurrent = false;
          _pendingResult = null;
          return;
        }
        // Keep the pending flag while another cover sits above; a later
        // uncover triggers didChangeDependencies again.
        if (!current.isCurrent) return;
        _closeWhenCurrent = false;
        final result = _pendingResult;
        _pendingResult = null;
        _popNow(result);
      });
    }
  }
}
