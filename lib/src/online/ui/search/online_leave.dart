import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import 'online_locations.dart';

/// Back to the page below, or to the online root when there is none (a page
/// opened by a link).
void leaveOnlinePage(BuildContext context) {
  final router = GoRouter.of(context);
  router.canPop() ? router.pop() : router.go(OnlineLocations.root);
}

/// A link without a usable query or id: nothing to show, so go back (or to
/// the root when there is no page below) once the frame is built.
class OnlineLeaveAfterFrame extends StatefulWidget {
  const OnlineLeaveAfterFrame({super.key});

  @override
  State<OnlineLeaveAfterFrame> createState() => _OnlineLeaveAfterFrameState();
}

class _OnlineLeaveAfterFrameState extends State<OnlineLeaveAfterFrame> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      leaveOnlinePage(context);
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
