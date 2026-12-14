import 'dart:math' as math;

import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/gestures.dart'
    show Drag, DragStartDetails, PointerDeviceKind;
import 'package:flutter/widgets.dart';

import 'k_pull_controller.dart';
import 'k_pull_scope.dart';

/// A [ScrollController] whose position hands downward drags at the top edge
/// over to the nearest [KPullScope] in the same gesture.
class KPullScrollController extends ScrollController {
  KPullScrollController({super.debugLabel, super.initialScrollOffset}) : super(keepScrollOffset: false);

  @override
  ScrollPosition createScrollPosition(
    ScrollPhysics physics,
    ScrollContext context,
    ScrollPosition? oldPosition,
  ) => KPullScrollPosition(
    physics: physics,
    context: context,
    oldPosition: oldPosition,
    initialPixels: initialScrollOffset,
    debugLabel: debugLabel,
  );
}

/// Scroll position that decides per move whether a vertical drag scrolls the
/// list or drives the enclosing [KPullScope].
class KPullScrollPosition extends ScrollPositionWithSingleContext {
  KPullScrollPosition({
    required super.physics,
    required super.context,
    super.initialPixels,
    super.oldPosition,
    super.debugLabel,
  }) : super(keepScrollOffset: false);

  KPullDrag? _pull;
  double _p = 0;
  double _sum = 0;
  bool _carried = false;
  bool _mayPull = false;
  bool _swallow = false;
  bool _startedAboveTop = false;
  PointerDeviceKind? _kind;

  KPullScopeState? get _scope => KPullScope.maybeOf(context.storageContext);

  bool get atTop =>
      pixels <= minScrollExtent + math.max(precisionErrorTolerance, 1e-7);

  bool get fits => maxScrollExtent <= minScrollExtent;
  bool get atEnd => pixels >= maxScrollExtent - math.max(precisionErrorTolerance, 1e-7);

  @override
  Drag drag(DragStartDetails details, VoidCallback dragCancelCallback) {
    final scope = _scope;
    final kind = details.kind;
    _pull = null;
    _p = 0;
    _sum = 0;
    _carried = false;
    _startedAboveTop = !atTop;
    _kind = kind;
    _swallow = scope != null && kind == PointerDeviceKind.mouse && !fits;
    _mayPull = scope != null && kind != PointerDeviceKind.trackpad && !_swallow;
    return super.drag(details, dragCancelCallback);
  }

  @override
  void applyUserOffset(double delta) {
    _sum += delta;
    if (_swallow) return;
    if (!_mayPull) {
      super.applyUserOffset(delta);
      return;
    }
    if (delta > 0) {
      final scrollPart = _p < 0
          ? 0.0
          : (pixels - minScrollExtent).clamp(0.0, delta);
      if (scrollPart > 0) super.applyUserOffset(scrollPart);
      var rest = delta - scrollPart;
      if (rest > 0) {
        final scope = _scope;
        if (scope == null) {
          super.applyUserOffset(rest);
          return;
        }
        _pull ??= scope.start();
        if (!_carried) {
          final downY = scope.downY;
          final fingerY = scope.fingerY;
          if (downY != null && fingerY != null) {
            final extra = (fingerY - downY) - _sum;
            if (extra > 0) rest += extra;
          }
          _carried = true;
        }
        final moved = _pull!.update(-rest);
        _p += moved;
        final unmoved = rest + moved;
        if (unmoved > 0) super.applyUserOffset(unmoved);
      }
      return;
    }
    if (delta < 0) {
      var rest = delta;
      if (_p < 0 && _pull != null) {
        final give = math.min(-rest, -_p);
        final moved = _pull!.update(give);
        _p += moved;
        rest += moved;
      }
      if (rest < 0 && !fits) {
        super.applyUserOffset(rest);
      }
    }
  }

  @override
  void goBallistic(double velocity) {
    if (_swallow) {
      super.goBallistic(0);
      return;
    }
    if (_pull != null) {
      final pull = _pull!;
      final moved = _p != 0;
      // Mouse drags and drags that started while scrolled settle by distance only.
      final speed = _kind == PointerDeviceKind.mouse || _startedAboveTop
          ? 0.0
          : velocity;
      _pull = null;
      _p = 0;
      if (moved) {
        pull.end(speed);
        super.goBallistic(0);
      } else {
        pull.end(0);
        super.goBallistic(velocity);
      }
      return;
    }
    super.goBallistic(velocity);
  }

  @override
  void beginActivity(ScrollActivity? newActivity) {
    if (_pull != null &&
        newActivity is! DragScrollActivity &&
        newActivity is! BallisticScrollActivity) {
      final pull = _pull!;
      _pull = null;
      _p = 0;
      pull.cancel();
    }
    super.beginActivity(newActivity);
  }

  @override
  void dispose() {
    final pull = _pull;
    _pull = null;
    pull?.cancel();
    super.dispose();
  }
}
