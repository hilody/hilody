import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import 'k_fast_scroll_target.dart';

/// Which rows are built and which focus node each holds, so a jump can hand
/// keyboard focus to the row it landed on. Owned by the scroller; rows reach
/// it through [KFastScrollRowFocus].
class KFastScrollRows {
  /// Frames to wait for the target row to be built after a jump.
  static const int maxFrames = 8;

  final _nodes = <int, FocusNode>{};
  int _token = 0;
  bool _disposed = false;

  void register(int index, FocusNode node) => _nodes[index] = node;

  void unregister(int index, FocusNode node) {
    if (identical(_nodes[index], node)) _nodes.remove(index);
  }

  /// Waits (at most [maxFrames] frames) for row [index] to be built, then
  /// focuses the row's own focus node (the outermost focusable below it, not
  /// a button inside the row) and calls [done] with true. When the row never
  /// appears or holds nothing focusable, [done] gets false.
  /// A newer call or [dispose] cancels this one silently.
  void reach(int index, void Function(bool focusedRow) done) {
    final token = ++_token;
    var frames = 0;
    void check(Duration _) {
      if (_disposed || token != _token) return;
      final row = _nodes[index];
      if (row != null) {
        // Flutter lists a node's descendants children first, so the first
        // entry is a button inside the row; take the outermost instead.
        final focusable = row.traversalDescendants
            .where((n) => n.canRequestFocus && !n.skipTraversal)
            .toList();
        final target = focusable
            .where((n) => !n.ancestors.any(focusable.contains))
            .firstOrNull;
        target?.requestFocus();
        done(target != null);
      } else if (++frames >= maxFrames) {
        done(false);
      } else {
        SchedulerBinding.instance
          ..addPostFrameCallback(check)
          ..scheduleFrame();
      }
    }

    SchedulerBinding.instance
      ..addPostFrameCallback(check)
      ..scheduleFrame();
  }

  void cancel() => _token++;

  void dispose() => _disposed = true;
}

class _RowsScope extends InheritedWidget {
  const _RowsScope({required this.rows, required super.child});

  final KFastScrollRows rows;

  @override
  bool updateShouldNotify(_RowsScope old) => !identical(rows, old.rows);
}

/// Gives the rows below a [KFastScrollRows] to register with.
class KFastScrollRowsScope extends StatelessWidget {
  const KFastScrollRowsScope({
    super.key,
    required this.rows,
    required this.child,
  });

  final KFastScrollRows rows;
  final Widget child;

  @override
  Widget build(BuildContext context) => _RowsScope(rows: rows, child: child);
}

/// Wrap a list row in it so a jump by typing can move keyboard focus to the
/// row. Optional: without it the scroller keeps focus on the list and draws a
/// ring on the row. Adds a [Focus] that is neither focusable nor a Tab stop.
class KFastScrollRowFocus extends StatefulWidget {
  const KFastScrollRowFocus({
    super.key,
    required this.index,
    required this.child,
  });

  /// Global index of the row.
  final int index;
  final Widget child;

  @override
  State<KFastScrollRowFocus> createState() => _KFastScrollRowFocusState();
}

class _KFastScrollRowFocusState extends State<KFastScrollRowFocus> {
  final _node = FocusNode(
    debugLabel: 'KFastScrollRowFocus',
    canRequestFocus: false,
    skipTraversal: true,
  );
  KFastScrollRows? _rows;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final rows = context.dependOnInheritedWidgetOfExactType<_RowsScope>()?.rows;
    if (!identical(rows, _rows)) {
      _rows?.unregister(widget.index, _node);
      _rows = rows;
      rows?.register(widget.index, _node);
    }
  }

  @override
  void didUpdateWidget(KFastScrollRowFocus old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) {
      _rows?.unregister(old.index, _node);
      _rows?.register(widget.index, _node);
    }
  }

  @override
  void dispose() {
    _rows?.unregister(widget.index, _node);
    _node.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Focus(
    focusNode: _node,
    canRequestFocus: false,
    skipTraversal: true,
    child: widget.child,
  );
}

/// The 2 px `primary` ring on a row that has keyboard focus by proxy (the
/// list holds focus, the row is not built or holds nothing focusable).
class KFastScrollRing extends StatelessWidget {
  const KFastScrollRing({super.key, required this.rect, required this.repaint});

  /// Top and height of the row in this widget's coordinates; null hides it.
  final KFastScrollRect? Function() rect;
  final Listenable repaint;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: CustomPaint(
      painter: _RingPainter(
        rect: rect,
        repaint: repaint,
        color: Theme.of(context).colorScheme.primary,
      ),
    ),
  );
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.rect,
    required Listenable repaint,
    required this.color,
  }) : super(repaint: repaint);

  static const double _width = 2;

  final KFastScrollRect? Function() rect;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final r = rect();
    if (r == null) return;
    final box =
        (r.left != null && r.width != null
                ? Rect.fromLTWH(r.left!, r.top, r.width!, r.height)
                : Rect.fromLTWH(
                    KSpace.x2,
                    r.top,
                    size.width - 2 * KSpace.x2,
                    r.height,
                  ))
            .deflate(_width / 2);
    canvas.drawRRect(
      KRadius.xs.toRRect(box),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = _width
        ..color = color,
    );
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.color != color || old.rect != rect;
}
