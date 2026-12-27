import 'package:flutter/foundation.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

part 'k_floating_floor_scope.dart';

/// Says "nothing floating may stand lower than the top of [child]": a bottom
/// bar, an input row, a snack bar.
///
/// It counts only while its route and every route around it, up to the scope,
/// are the top ones, its tickers run and the child has a height. The place is where the child stands once its page has
/// arrived, so a page still sliding in does not report a passing position.
/// Without a [KFloatingFloorScope] above it does nothing.
class KFloatingFloor extends StatefulWidget {
  const KFloatingFloor({super.key, this.above = 0, required this.child});

  /// How far over the child's top the floor lies (padding its parent adds).
  final double above;
  final Widget child;

  @override
  State<KFloatingFloor> createState() => _KFloatingFloorState();
}

class _KFloatingFloorState extends State<KFloatingFloor>
    with WidgetsBindingObserver {
  KFloatingFloorController? _scope;
  ModalRoute<Object?>? _route;
  Animation<double>? _animation;
  bool _ticking = true;
  bool _scheduled = false;

  /// Inside a navigator that is itself inside a route. A route pushed over that
  /// one tells nothing to this subtree, so the floor looks after every frame.
  bool _nested = false;
  bool _watching = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = KFloatingFloorScope.maybeOf(context);
    if (scope != _scope) _scope?._report(this, null);
    _scope = scope;
    // Each of these may move the child or stop it counting.
    MediaQuery.maybeOf(context);
    _ticking = TickerMode.valuesOf(context).enabled;
    _route = ModalRoute.of(context);
    if (_animation != _route?.animation) {
      _animation?.removeStatusListener(_onStatus);
      _animation = _route?.animation?..addStatusListener(_onStatus);
    }
    _schedule();
  }

  @override
  void didUpdateWidget(KFloatingFloor oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.above != widget.above) _schedule();
  }

  @override
  void didChangeMetrics() => _schedule();

  void _onStatus(AnimationStatus status) {
    if (status == AnimationStatus.completed) _schedule();
  }

  void _schedule() {
    if (_scheduled || _scope == null) return;
    _scheduled = true;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) => _measure())
      ..ensureVisualUpdate();
  }

  void _measure() {
    _scheduled = false;
    if (!mounted) return;
    _scope?._report(this, _top());
    if (!_nested || _watching) return;
    _watching = true;
    // Asks for no frame: an idle app stays idle.
    SchedulerBinding.instance.addPostFrameCallback((_) {
      _watching = false;
      _measure();
    });
  }

  double? _top() {
    final box = context.findRenderObject();
    final scopeContext = _scope!._context;
    if (box is! RenderBox || !box.hasSize || box.size.height <= 0) return null;
    if (!_ticking || !(_route?.isCurrent ?? true) || !scopeContext.mounted) {
      return null;
    }
    // Page by page up to the scope, each measured inside its own page box:
    // the transforms of a page transition lie outside it.
    var from = box;
    var route = _route;
    var offset = Offset.zero;
    while (route != null) {
      final page = route.subtreeContext?.findRenderObject();
      final navigator = route.navigator;
      if (page is! RenderBox || navigator == null) break;
      offset += from.localToGlobal(Offset.zero, ancestor: page);
      from = navigator.context.findRenderObject()! as RenderBox;
      // Not ModalRoute.of(navigator.context): that would rebuild the navigator,
      // and all its pages, on every change of the route around it.
      final outer = navigator.context.findAncestorStateOfType<NavigatorState>();
      if (outer == null || !_isUnder(outer.context, scopeContext)) break;
      _nested = true;
      final top = _topRoute(outer);
      if (top is! ModalRoute ||
          !_isUnder(navigator.context, top.subtreeContext)) {
        return null;
      }
      route = top;
    }
    final scopeBox = scopeContext.findRenderObject();
    offset += from.localToGlobal(Offset.zero, ancestor: scopeBox);
    // A page kept alive off screen is not painted: it has no place.
    if (!offset.dy.isFinite) return null;
    return offset.dy - widget.above;
  }

  static bool _isUnder(BuildContext context, BuildContext? ancestor) {
    var under = false;
    context.visitAncestorElements((element) {
      under = identical(element, ancestor);
      return !under;
    });
    return under;
  }

  static Route<Object?>? _topRoute(NavigatorState navigator) {
    Route<Object?>? top;
    // Stops at the first route, so nothing is popped.
    navigator.popUntil((route) {
      top = route;
      return true;
    });
    return top;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _animation?.removeStatusListener(_onStatus);
    _scope?._report(this, null);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _PaintWatch(onPaint: _schedule, child: widget.child);
}

/// Tells when its child was painted again: a parent may move a child without
/// laying it out.
class _PaintWatch extends SingleChildRenderObjectWidget {
  const _PaintWatch({required this.onPaint, required super.child});

  final VoidCallback onPaint;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderPaintWatch(onPaint);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderPaintWatch renderObject,
  ) => renderObject.onPaint = onPaint;
}

class _RenderPaintWatch extends RenderProxyBox {
  _RenderPaintWatch(this.onPaint);

  VoidCallback onPaint;

  @override
  void paint(PaintingContext context, Offset offset) {
    onPaint();
    super.paint(context, offset);
  }
}
