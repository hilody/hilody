import 'package:material_ui/material_ui.dart';

import '../../../library/ui/leave_page.dart';
import 'online_locations.dart';

/// [leavePage] for an online page: the online root when nothing is below.
void leaveOnlinePage(BuildContext context) =>
    leavePage(context, fallback: OnlineLocations.root);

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
      if (!pageCanLeave(context)) {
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
