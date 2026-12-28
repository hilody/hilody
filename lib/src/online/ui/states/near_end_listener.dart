import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:material_ui/material_ui.dart';

/// Calls [onNearEnd] while the vertical scroll below is within one viewport
/// of its end: on scrolling, when the metrics change and after each rebuild.
/// Content that stays shorter than the window changes no metric when a page
/// is added, so only the rebuild tells. The callee ignores calls it cannot
/// use, a failed page included.
class NearEndListener extends StatefulWidget {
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

  @override
  State<NearEndListener> createState() => _NearEndListenerState();
}

class _NearEndListenerState extends State<NearEndListener> {
  /// The list below, read again after a rebuild.
  ScrollableState? _list;

  @override
  void didUpdateWidget(NearEndListener old) {
    super.didUpdateWidget(old);
    // After the frame, so the new rows are laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final list = _list;
      if (widget.stalled || list == null || !list.mounted) return;
      if (list.position.hasContentDimensions) _check(list.position);
    });
  }

  bool _check(ScrollMetrics m) {
    if (m.axis == Axis.vertical && m.extentAfter < m.viewportDimension) {
      widget.onNearEnd();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) =>
      NotificationListener<ScrollNotification>(
        onNotification: (n) =>
            !widget.stalled ||
                n is UserScrollNotification &&
                    n.direction == ScrollDirection.reverse
            ? _check(n.metrics)
            : false,
        child: NotificationListener<ScrollMetricsNotification>(
          onNotification: (n) {
            if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
              _list = n.context.findAncestorStateOfType<ScrollableState>();
            }
            return widget.stalled ? false : _check(n.metrics);
          },
          child: widget.child,
        ),
      );
}
