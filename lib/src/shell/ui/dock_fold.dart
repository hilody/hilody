import 'package:flutter/rendering.dart' show ScrollDirection;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

/// Scroll down this far to fold the dock, up this far to bring it back.
const double _foldAfter = 24;
const double _unfoldAfter = 16;

/// Closer than this to the top, the dock is whole.
const double _top = 8;

/// The fold starts only with this much to scroll beyond what it frees.
const double _spare = 40;

/// Folds the mobile dock while the user scrolls a page down, and provides
/// [KDockFold] to the dock and the pages. [DockFoldScrolls] feeds it.
class DockFold extends StatefulWidget {
  const DockFold({
    super.key,
    required this.enabled,
    required this.distance,
    required this.page,
    required this.onFold,
    required this.child,
  });

  /// False where nothing folds: the dock is then whole at once.
  final bool enabled;

  /// How far the dock folds: the room the blocks that leave give back.
  final double distance;

  /// Changes when what the dock sits under does: the dock comes back.
  final Object page;

  final VoidCallback onFold;
  final Widget child;

  @override
  State<DockFold> createState() => _DockFoldState();
}

/// What one scrollable has done: whether the user moves it, and how far in one
/// direction.
class _Scroll {
  var byUser = false;
  double run = 0;
  var page = 0;
}

class _DockFoldState extends State<DockFold>
    with SingleTickerProviderStateMixin {
  late final _progress = AnimationController(vsync: this);
  final _scrolls = Expando<_Scroll>();
  var _folded = false;

  /// Counts the returns of the whole dock: every run starts over after one.
  var _page = 0;

  @override
  void didUpdateWidget(DockFold oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!widget.enabled) {
      // At once: a page going over the app stops this ticker, and measures the
      // dock when it shrinks back.
      _folded = false;
      _page++;
      _progress.value = 0;
    } else if (widget.page != oldWidget.page) {
      _page++;
      _folded = false;
      _run();
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  void _run() => _progress.animateTo(
    _folded ? 1 : 0,
    duration: MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : KMotion.normal,
    curve: Curves.easeOutCubic,
  );

  void _fold(bool folded) {
    if (folded == _folded || folded && !widget.enabled) return;
    if (folded) widget.onFold();
    setState(() => _folded = folded);
    _run();
  }

  void _unfold() {
    _page++;
    _fold(false);
  }

  void _onScroll(ScrollNotification n) {
    final context = n.context;
    final m = n.metrics;
    if (context == null || m.axis != Axis.vertical) return;
    final scroll = _scrolls[context] ??= _Scroll();
    // The app's own jumps and animations, and a position corrected for a new
    // padding, leave the direction idle.
    if (n is UserScrollNotification) {
      scroll.byUser = n.direction != ScrollDirection.idle;
      return;
    }
    if (n is! ScrollUpdateNotification || !scroll.byUser) return;
    double inRange(double v) =>
        v.clamp(m.minScrollExtent, m.maxScrollExtent).toDouble();
    final at = inRange(m.pixels);
    // A bounce past an end does not count.
    final moved = at - inRange(m.pixels - (n.scrollDelta ?? 0));
    if (moved == 0) return;
    if (scroll.page != _page || scroll.run.sign != moved.sign) scroll.run = 0;
    scroll
      ..page = _page
      ..run += moved;
    if (scroll.run < -_unfoldAfter || _noRoom(m)) {
      _fold(false);
    } else if (scroll.run > _foldAfter &&
        m.maxScrollExtent - at > widget.distance + _spare) {
      _fold(true);
    }
  }

  /// Near the top, or so near the end that folding would leave a hole under the
  /// last row: the whole dock.
  bool _noRoom(ScrollMetrics m) =>
      m.pixels - m.minScrollExtent < _top ||
      m.maxScrollExtent - m.pixels < widget.distance;

  /// A page that changed under a folded dock and has no room left to scroll
  /// (a folder, a filter) would keep the bar away for good.
  void _onMetrics(ScrollMetricsNotification n) {
    final m = n.metrics;
    if (!_folded || n.depth != 0 || m.axis != Axis.vertical) return;
    // A tab kept off stage is still laid out: its changes are not this page's.
    if (!TickerMode.getValuesNotifier(n.context).value.enabled) return;
    if (_noRoom(m)) _fold(false);
  }

  @override
  Widget build(BuildContext context) => KDockFold(
    progress: _progress,
    distance: widget.distance,
    folded: _folded,
    unfold: _unfold,
    child: widget.child,
  );
}

/// The pages whose scrolling folds the dock of the [DockFold] above. The dock
/// itself stays outside: its lists do not count.
class DockFoldScrolls extends StatelessWidget {
  const DockFoldScrolls({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fold = context.findAncestorStateOfType<_DockFoldState>()!;
    return NotificationListener<ScrollMetricsNotification>(
      onNotification: (n) {
        fold._onMetrics(n);
        return false;
      },
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          fold._onScroll(n);
          return false;
        },
        child: child,
      ),
    );
  }
}
