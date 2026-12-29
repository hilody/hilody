import 'package:flutter/gestures.dart' show PointerScrollEvent;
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
    this.byScroll = false,
  });

  final VoidCallback onNearEnd;
  final Widget child;

  /// The last load gave up: only a new scroll by the user calls again, not
  /// the content changing under it.
  final bool stalled;

  /// One call for each scroll of the user that reaches the end, however it is
  /// made (drag, wheel, keys); never for content or size changes.
  final bool byScroll;

  @override
  State<NearEndListener> createState() => _NearEndListenerState();
}

class _NearEndListenerState extends State<NearEndListener> {
  /// The list below, read again after a rebuild.
  ScrollableState? _list;

  /// Where the scroll under way began, and whether it has called yet.
  double? _from;
  bool _asked = false;

  bool get _quiet => widget.stalled || widget.byScroll;

  @override
  void didUpdateWidget(NearEndListener old) {
    super.didUpdateWidget(old);
    // After the frame, so the new rows are laid out.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final list = _list;
      if (_quiet || list == null || !list.mounted) return;
      if (list.position.hasContentDimensions) _check(list.position);
    });
  }

  bool _nearEnd(ScrollMetrics m) =>
      m.axis == Axis.vertical && m.extentAfter < m.viewportDimension;

  bool _check(ScrollMetrics m) {
    if (_nearEnd(m)) widget.onNearEnd();
    return false;
  }

  /// [byScroll]: a drag calls as it starts near the end; any scroll that
  /// comes to rest further on and near the end calls then, unless it has.
  bool _onUserScroll(ScrollNotification n) {
    if (n.metrics.axis != Axis.vertical) return false;
    if (n is ScrollStartNotification) {
      _from = n.metrics.pixels;
    } else if (n is UserScrollNotification) {
      if (n.direction == ScrollDirection.reverse) _ask(n.metrics);
    } else if (n is ScrollEndNotification) {
      final from = _from;
      if (from != null && n.metrics.pixels > from) _ask(n.metrics);
      _from = null;
      _asked = false;
    }
    return false;
  }

  void _ask(ScrollMetrics m) {
    if (_asked || !_nearEnd(m)) return;
    _asked = true;
    widget.onNearEnd();
  }

  /// A wheel turned at the very end moves nothing, so no notification tells.
  void _onWheel(PointerScrollEvent e) {
    final list = _list;
    if (e.scrollDelta.dy <= 0 || list == null || !list.mounted) return;
    if (list.position.extentAfter == 0) widget.onNearEnd();
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerSignal: (e) {
      if (widget.byScroll && e is PointerScrollEvent) _onWheel(e);
    },
    child: NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (widget.byScroll) return _onUserScroll(n);
        if (!widget.stalled ||
            n is UserScrollNotification &&
                n.direction == ScrollDirection.reverse) {
          return _check(n.metrics);
        }
        return false;
      },
      child: NotificationListener<ScrollMetricsNotification>(
        onNotification: (n) {
          if (n.depth == 0 && n.metrics.axis == Axis.vertical) {
            _list = n.context.findAncestorStateOfType<ScrollableState>();
          }
          return _quiet ? false : _check(n.metrics);
        },
        child: widget.child,
      ),
    ),
  );
}
