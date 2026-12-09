import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/detail/detail_header.dart';
import '../detail/detail_states.dart' show DetailEmptyView;
import '../search/online_locations.dart';

/// The section is no longer a cut `list` of its owner. While the page is the
/// current route of its own navigator it leaves once. Covered there by
/// another page it shows an empty view and leaves once it is current again.
/// Routes on the root navigator (menus, dialogs) do not count as covering:
/// the page goes away behind them and leaves them open.
class SectionGone extends StatefulWidget {
  const SectionGone({super.key});

  @override
  State<SectionGone> createState() => _SectionGoneState();
}

class _SectionGoneState extends State<SectionGone> {
  bool _leaving = false;

  @override
  Widget build(BuildContext context) {
    // Reading the route's state subscribes: the build runs again when the
    // page's own route becomes the current one.
    if (ModalRoute.isCurrentOf(context) != false) _leaving = true;
    if (_leaving) return const _LeaveOnce();
    return const DetailFrame(
      shellActions: false,
      title: '',
      titleInContent: false,
      fallback: OnlineLocations.root,
      child: DetailEmptyView(),
    );
  }
}

/// Leaves after the frame through the page's own navigator (never a pop that
/// could hit a route above it), or goes to the
/// online root when there is no page below.
class _LeaveOnce extends StatefulWidget {
  const _LeaveOnce();

  @override
  State<_LeaveOnce> createState() => _LeaveOnceState();
}

class _LeaveOnceState extends State<_LeaveOnce> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final navigator = Navigator.of(context);
      navigator.canPop()
          ? navigator.pop()
          : GoRouter.of(context).go(OnlineLocations.root);
    });
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
