import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

/// Takes the page of [context] off the screen: back to the page below it in
/// its own navigator, or to [fallback] when nothing is below (a page opened by
/// a link). It never asks the app router to pop: that pops whatever is on top
/// of the app, which may be another tab's page or a dialog.
void leavePage(BuildContext context, {required String fallback}) {
  final navigator = Navigator.of(context);
  if (navigator.canPop()) {
    navigator.pop();
  } else {
    GoRouter.of(context).go(fallback);
  }
}

/// Whether the page of [context] is the one on screen and can leave now:
/// shown (not in a hidden tab, not under another page) and the current route
/// of its navigator and of every navigator around it (no dialog, sheet, menu
/// or page above the shell on top of it), with no back gesture running.
bool pageCanLeave(BuildContext context) {
  if (!TickerMode.valuesOf(context).enabled) return false;
  BuildContext? at = context;
  while (at != null) {
    final route = ModalRoute.of(at);
    if (route == null) return true;
    final navigator = route.navigator;
    if (navigator == null || !route.isCurrent) return false;
    if (navigator.userGestureInProgress) return false;
    at = navigator.context;
  }
  return true;
}

/// [leavePage] after a wait: once, on the first frame where the page of
/// [context] is the one on screen. The user may be on another tab or page by
/// now, and that one must stay.
void leavePageWhenShown(BuildContext context, {required String fallback}) {
  void check() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!context.mounted) return;
      if (pageCanLeave(context)) {
        leavePage(context, fallback: fallback);
      } else {
        check();
      }
    });
  }

  check();
  // A post-frame callback does not ask for a frame, and after a wait none may
  // be coming. Only here: asking on every retry would repaint without end.
  WidgetsBinding.instance.ensureVisualUpdate();
}
