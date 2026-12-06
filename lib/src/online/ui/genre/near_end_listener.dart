import 'package:material_ui/material_ui.dart';

/// Calls [onNearEnd] while the vertical scroll below is within one viewport
/// of its end, on scrolling and when the content grows (a short first page
/// has no scroll to listen for). The callee ignores calls it cannot use.
class NearEndListener extends StatelessWidget {
  const NearEndListener({
    super.key,
    required this.onNearEnd,
    required this.child,
  });

  final VoidCallback onNearEnd;
  final Widget child;

  bool _check(ScrollMetrics m) {
    if (m.axis == Axis.vertical && m.extentAfter < m.viewportDimension) {
      onNearEnd();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: (n) => _check(n.metrics),
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) => _check(n.metrics),
          child: child,
        ),
      );
}
