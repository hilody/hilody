import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'online_locations.dart';

/// Takes the online page of [context] off the screen: back to the page below
/// it in its own navigator, or to the online root when nothing is below (a
/// page opened by a link). It never asks the app router to pop: that pops
/// whatever is on top of the app, which may be another tab's page or a dialog.
void leaveOnlinePage(BuildContext context) {
  final navigator = Navigator.of(context);
  if (navigator.canPop()) {
    navigator.pop();
  } else {
    GoRouter.of(context).go(OnlineLocations.root);
  }
}

/// Whether the page of [context] is the one on screen and can leave now:
/// shown (not in a hidden tab, not under another page) and the current route
/// of its navigator and of every navigator around it (no dialog, sheet, menu
/// or page above the shell on top of it), with no back gesture running.
bool onlinePageCanLeave(BuildContext context) {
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

/// A page with nothing of its own to show (its plugin is gone, its link is
/// not usable, or it only passes on to another page): leaves once, as soon as
/// it is the page on screen. While something covers it or its tab is hidden it
/// waits, and checks again after each frame (a closing dialog or a tab shown
/// again always brings one). A lower page of a stack becomes the current one
/// when the page above it has left.
class OnlineLeaveAfterFrame extends StatefulWidget {
  const OnlineLeaveAfterFrame({
    super.key,
    this.leave = leaveOnlinePage,
    this.child = const SizedBox.shrink(),
  });

  /// How it leaves; called once, with the page on screen.
  final void Function(BuildContext context) leave;

  /// Shown while it waits.
  final Widget child;

  @override
  State<OnlineLeaveAfterFrame> createState() => _OnlineLeaveAfterFrameState();
}

class _OnlineLeaveAfterFrameState extends State<OnlineLeaveAfterFrame> {
  bool _left = false;
  bool _checking = false;

  @override
  void initState() {
    super.initState();
    _checkAfterFrame();
  }

  void _checkAfterFrame() {
    if (_checking || _left) return;
    _checking = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _checking = false;
      if (!mounted || _left) return;
      if (!onlinePageCanLeave(context)) {
        _checkAfterFrame();
        return;
      }
      _left = true;
      widget.leave(context);
    });
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
