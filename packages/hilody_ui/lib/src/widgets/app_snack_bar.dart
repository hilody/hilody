import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// Floating snack bar through the nearest [ScaffoldMessenger]; replaces the
/// one on screen. The shell supplies the bottom inset so it clears the mini
/// player or player bar. By default it always closes after [duration], also
/// with an action (Material keeps an action snack bar until tapped unless
/// `persist: false`), so an "Undo" never outlives its undo window.
///
/// With [persistent] true, the bar stays on screen with a close icon until the
/// user taps its action, taps the close icon, swipes it away, or another snack
/// bar replaces it.
///
/// [onClosedWithoutAction] runs when it closes for any reason but a tap on the
/// action (timeout, swipe, close icon, replaced by another snack bar): an Undo
/// toast commits its removal there. Use a messenger that outlives the page
/// (capture it before an await, see [showAppSnackBarOn]): if the messenger is
/// disposed before the snack bar closes, the callback never runs.
void showAppSnackBar(
  BuildContext context,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  Duration duration = const Duration(seconds: 4),
  VoidCallback? onClosedWithoutAction,
  bool persistent = false,
}) {
  showAppSnackBarOn(
    ScaffoldMessenger.of(context),
    message,
    actionLabel: actionLabel,
    onAction: onAction,
    duration: duration,
    onClosedWithoutAction: onClosedWithoutAction,
    persistent: persistent,
  );
}

/// [showAppSnackBar] on a [ScaffoldMessengerState] captured earlier, for
/// callers that show it after an await when their context may be gone.
///
/// [wrapContent] puts the message text inside another widget (a caller that
/// needs to know when the toast is built). [hideCurrent] false leaves the toast
/// on screen alone, for a caller that already removed its own. [persistent]
/// true keeps the bar open with a close icon until dismissed or replaced.
ScaffoldFeatureController<SnackBar, SnackBarClosedReason> showAppSnackBarOn(
  ScaffoldMessengerState messenger,
  String message, {
  String? actionLabel,
  VoidCallback? onAction,
  Duration duration = const Duration(seconds: 4),
  VoidCallback? onClosedWithoutAction,
  Widget Function(Widget text)? wrapContent,
  bool hideCurrent = true,
  bool persistent = false,
}) {
  final hasAction = actionLabel != null && onAction != null;
  if (hideCurrent) messenger.hideCurrentSnackBar();
  final text = Text(message);
  final shown = messenger.showSnackBar(
    SnackBar(
      content: wrapContent == null ? text : wrapContent(text),
      duration: duration,
      persist: persistent,
      showCloseIcon: persistent,
      behavior: SnackBarBehavior.floating,
      action: hasAction
          ? SnackBarAction(label: actionLabel, onPressed: onAction)
          : null,
    ),
  );
  if (onClosedWithoutAction != null) {
    unawaited(
      shown.closed.then((reason) {
        if (reason != SnackBarClosedReason.action) onClosedWithoutAction();
      }),
    );
  }
  return shown;
}
