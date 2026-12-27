import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

/// Calls [onNearEnd] while the vertical scroll below is within one viewport
/// of its end, on scrolling and when the content grows (a short first page
/// has no scroll to listen for). The callee ignores calls it cannot use.
class NearEndListener extends StatelessWidget {
  const NearEndListener({
    super.key,
    required this.onNearEnd,
    required this.child,
    this.stalled = false,
  });

  final VoidCallback onNearEnd;
  final Widget child;

  /// The last load gave up: only a new scroll by the user calls again, not
  /// the content changing under it.
  final bool stalled;

  bool _check(ScrollMetrics m) {
    if (m.axis == Axis.vertical && m.extentAfter < m.viewportDimension) {
      onNearEnd();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: (n) =>
            !stalled ||
                n is UserScrollNotification &&
                    n.direction == ScrollDirection.reverse
            ? _check(n.metrics)
            : false,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) => stalled ? false : _check(n.metrics),
          child: child,
        ),
      );
}
