import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show precisionErrorTolerance;
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/k_motion.dart';
import 'k_busy_modal_scope.dart';
import 'k_sheet_extent.dart';

/// Drags the enclosing [BottomSheet] from anywhere in its body.
///
/// A plain area drags the sheet directly. A vertical list scrolls first and
/// hands over only the part of the finger delta it cannot use, within the same
/// delta. Both move the route's own animation controller, so the scrim and a
/// receding parent sheet follow the finger. Replaces the framework drag
/// (`enableDrag`), which a list inside the sheet always beats.
class KSheetDrag extends StatefulWidget {
  const KSheetDrag({super.key, required this.enabled, required this.child});

  /// A slower or shorter pull than these springs back.
  static const double flingVelocity = 700;
  static const double flingMinDistance = 12;

  final bool enabled;
  final Widget child;

  @override
  State<KSheetDrag> createState() => _KSheetDragState();
}

/// Internal bridge used by [KSheetDiscardGuard] to intercept a drag dismissal.
class KSheetDiscardScope extends InheritedWidget {
  const KSheetDiscardScope({
    super.key,
    required this.register,
    required super.child,
  });

  final VoidCallback Function({
    required bool Function() needed,
    required Future<bool> Function() ask,
  })
  register;

  static KSheetDiscardScope? of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KSheetDiscardScope>();

  @override
  bool updateShouldNotify(KSheetDiscardScope oldWidget) => false;
}

class _DiscardEntry {
  _DiscardEntry({required this.needed, required this.ask});
  final bool Function() needed;
  final Future<bool> Function() ask;
  bool asking = false;
}

class _KSheetDragState extends State<KSheetDrag>
    with SingleTickerProviderStateMixin {
  late final _extent = KSheetExtentController(this);
  bool _startedAboveLow = false;

  @override
  void dispose() {
    _extent.dispose();
    super.dispose();
  }

  // One instance for the whole life: a new one on each build would make every
  // list inside replace its scroll position.
  late final ScrollPhysics _physics = _SheetScrollPhysics(
    this,
    parent: const ClampingScrollPhysics(
      parent: RangeMaintainingScrollPhysics(),
    ),
  );

  double _height = 0;
  bool _dragging = false;

  /// The list the running drag comes from, null for a plain area.
  BuildContext? _list;

  /// Lists a finger is dragging. A screen reader scrolls through the same calls
  /// but names no pointer.
  final Set<BuildContext> _held = {};

  /// The list scrolled first: speed alone does not close the sheet then.
  bool _scrolledFirst = false;
  int _pointers = 0;

  /// Outdates the callback of a spring the finger caught or a newer one.
  int _settle = 0;
  bool _settling = false;
  _DiscardEntry? _discard;

  BottomSheet? get _sheet =>
      context.findAncestorWidgetOfExactType<BottomSheet>();

  bool get _canDrag {
    final controller = _sheet?.animationController;
    return widget.enabled &&
        _height > 0 &&
        controller != null &&
        controller.status != AnimationStatus.reverse &&
        // Still opening: grabbing it would stop it halfway.
        (_dragging || _settling || !controller.isAnimating) &&
        !(_discard?.asking ?? false) &&
        !KBusyModalScope.isBusyNow(context) &&
        (ModalRoute.of(context)?.isCurrent ?? false);
  }

  /// True while a list holds the sheet away from its place.
  bool get _listHoldsSheet =>
      _dragging &&
      _list != null &&
      ((_sheet?.animationController?.value ?? 1) < 1 || _extent.between);

  /// Moves the sheet by a finger delta (down is positive) and returns the part
  /// it used. Restore any route displacement before growing the sheet.
  double _drag(double down, {BuildContext? list}) {
    if (down == 0 || !_canDrag) return 0;
    final sheet = _sheet!;
    final controller = sheet.animationController!;
    if (_dragging && !identical(list, _list)) return 0;
    final aboveLow = _extent.aboveLow;
    final restore = down < 0
        ? math.max(down, -(1 - controller.value) * _height)
        : 0.0;
    final resized = _extent.drag(down - restore);
    var shift = down < 0 ? restore : down - resized;
    // What rounding leaves over is not a pull on the sheet.
    if (shift.abs() < precisionErrorTolerance) shift = 0;
    final used = shift + resized;
    if (used == 0) return 0;
    if (!_dragging) {
      _startedAboveLow = aboveLow;
      _dragging = true;
      _list = list;
      _settle++;
      _settling = false;
      controller.stop();
      // Unbinds the sheet from its entry curve: it follows the finger 1:1.
      sheet.onDragStart?.call(DragStartDetails());
    }
    // A single downward delta may reach low and move the route. Its
    // translation will be painted with the new height, before the next tick.
    if (restore != 0) controller.value -= restore / _height;
    _height -= resized;
    if (shift > 0) controller.value -= shift / _height;
    return used;
  }

  /// Ends the drag once; [velocity] is in dp/s, down is positive.
  void _release(double velocity) {
    if (!_dragging) return;
    _dragging = false;
    if (!_canDrag) return _settleHere();
    final sheet = _sheet!;
    final shift = (1 - sheet.animationController!.value) * _height;
    _extent.release(
      context,
      shift > 0 ? 0 : velocity,
      KSheetDrag.flingVelocity,
    );
    if (_startedAboveLow) return _springBack(velocity);
    final close =
        (shift > _height / 2 && velocity > -KSheetDrag.flingVelocity) ||
        (shift >= KSheetDrag.flingMinDistance &&
            velocity > KSheetDrag.flingVelocity &&
            !(_list != null && _scrolledFirst));
    if (!close) return _springBack(velocity);
    final discard = _discard;
    if (discard != null && discard.needed() && !discard.asking) {
      discard.asking = true;
      _springBack(velocity);
      unawaited(_askDiscard(discard));
      return;
    }
    sheet.onDragEnd?.call(DragEndDetails(), isClosing: true);
    // Not maybePop: a body with its own Back levels (folder picker) would go
    // one level up instead of closing.
    Navigator.of(context).pop();
  }

  Future<void> _askDiscard(_DiscardEntry discard) async {
    final answer = await discard.ask();
    discard.asking = false;
    if (!mounted || _discard != discard || !discard.needed()) return;
    final route = ModalRoute.of(context);
    if (answer &&
        route?.isCurrent == true &&
        !KBusyModalScope.isBusyNow(context)) {
      Navigator.of(context).pop();
    }
  }

  /// Nothing may be dragged any more: to the nearest stop, never closing.
  void _settleHere() {
    _extent.release(context, 0, KSheetDrag.flingVelocity);
    _springBack(0);
  }

  void _springBack(double velocity) {
    final controller = _sheet?.animationController;
    // A route popped under the finger is already leaving: leave it alone.
    if (controller == null || ModalRoute.of(context)?.isActive != true) return;
    if (controller.value == 1) {
      _sheet?.onDragEnd?.call(DragEndDetails(), isClosing: false);
      return;
    }
    final settle = ++_settle;
    _settling = true;
    KSpring.animateTo(
      context,
      controller,
      1,
      KSpring.snappy,
      velocity: -velocity / _height,
    ).whenCompleteOrCancel(() {
      if (!mounted || settle != _settle) return;
      _settling = false;
      _sheet?.onDragEnd?.call(DragEndDetails(), isClosing: false);
    });
  }

  bool _onScroll(ScrollNotification notification) {
    final list = notification.context;
    if (list == null) return false;
    if (notification is ScrollStartNotification) {
      final kind = notification.dragDetails?.kind;
      if (kind != null && kind != PointerDeviceKind.trackpad) _held.add(list);
    } else if (notification is ScrollEndNotification) {
      _held.remove(list);
      // Only the finger leaving the dragging list ends the drag. Lists also
      // report an end after a fling, a jump or a new size, finger still down.
      final details = notification.dragDetails;
      if (details != null && identical(list, _list)) {
        _release(details.velocity.pixelsPerSecond.dy);
      }
    }
    return false;
  }

  bool _onMetrics(ScrollMetricsNotification notification) {
    final metrics = notification.metrics;
    if (metrics.axis == Axis.vertical &&
        !_SheetScrollPhysics._isNested(
          // Reported from below the list's own Scrollable.
          Scrollable.of(notification.context).context,
        )) {
      _extent.scrollable(metrics.maxScrollExtent - metrics.minScrollExtent);
    }
    return false;
  }

  void _pointerDown(PointerEvent _) {
    if (_pointers++ == 0) {
      _scrolledFirst = false;
      _extent.hold();
    }
  }

  void _pointerGone(PointerEvent event) {
    _pointers = math.max(0, _pointers - 1);
    if (_pointers > 0) return;
    if (event is PointerCancelEvent && _dragging) {
      // The system took the finger away: that is no decision to close.
      _dragging = false;
      _settleHere();
    }
    // A list replaced under the finger (loading finished) never reports its
    // end. Runs after the recognizers, which bring the real velocity.
    scheduleMicrotask(() {
      if (mounted && _pointers == 0) {
        _release(0);
        _extent.unhold();
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (KBusyModalScope.of(context) && _dragging) {
      _dragging = false;
      // Moving the route animation rebuilds the barrier: not during build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_dragging) _settleHere();
      });
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    // Counts fingers on the empty parts too, such as the grip band.
    behavior: HitTestBehavior.translucent,
    onPointerDown: _pointerDown,
    onPointerUp: _pointerGone,
    onPointerCancel: _pointerGone,
    child: NotificationListener<ScrollMetricsNotification>(
      onNotification: _onMetrics,
      child: NotificationListener<ScrollNotification>(
        onNotification: _onScroll,
        child: _SheetHeight(
          onHeight: (height) => _height = height,
          child: KSheetDiscardScope(
            register: ({required needed, required ask}) {
              final entry = _DiscardEntry(needed: needed, ask: ask);
              _discard = entry;
              return () {
                if (identical(_discard, entry)) _discard = null;
              };
            },
            child: RawGestureDetector(
              behavior: HitTestBehavior.translucent,
              excludeFromSemantics: true,
              gestures: {
                if (widget.enabled)
                  VerticalDragGestureRecognizer:
                      GestureRecognizerFactoryWithHandlers<
                        VerticalDragGestureRecognizer
                      >(
                        () => VerticalDragGestureRecognizer(debugOwner: this),
                        (recognizer) => recognizer
                          ..onlyAcceptDragOnThreshold = true
                          ..onUpdate = (details) {
                            _drag(details.primaryDelta ?? 0);
                          }
                          ..onEnd = (details) {
                            if (_list == null) {
                              _release(details.primaryVelocity ?? 0);
                            }
                          },
                      ),
              },
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context)
                    .copyWith(overscroll: false, physics: _physics),
                child: KSheetExtentScope(
                  controller: _extent,
                  child: widget.child,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Splits a finger delta between a vertical list and the sheet. Only a finger
/// moves the sheet: flings, the mouse wheel and jumps never reach
/// [applyPhysicsToUserOffset], and a screen reader's scroll is not in
/// [_KSheetDragState._held].
class _SheetScrollPhysics extends ScrollPhysics {
  const _SheetScrollPhysics(this.sheet, {super.parent});

  final _KSheetDragState sheet;

  @override
  _SheetScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _SheetScrollPhysics(sheet, parent: buildParent(ancestor));

  /// A list inside another vertical list never drags the sheet; one inside a
  /// horizontal pager does.
  static bool _isNested(BuildContext list) {
    var outer = list.findAncestorStateOfType<ScrollableState>();
    while (outer != null) {
      if (axisDirectionToAxis(outer.axisDirection) == Axis.vertical) {
        return true;
      }
      outer = outer.context.findAncestorStateOfType<ScrollableState>();
    }
    return false;
  }

  static bool _drags(ScrollPosition position) =>
      position.axis == Axis.vertical &&
      !_isNested(position.context.storageContext);

  /// A list keeps its finger while everything fits: growing the sheet to its
  /// natural edge would otherwise cancel the drag that does it.
  @override
  bool shouldAcceptUserOffset(ScrollMetrics position) =>
      sheet.widget.enabled && position is ScrollPosition && _drags(position) ||
      super.shouldAcceptUserOffset(position);

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if (position is! ScrollPosition ||
        !sheet._held.contains(position.context.notificationContext) ||
        !_drags(position)) {
      return super.applyPhysicsToUserOffset(position, offset);
    }
    final reversed = axisDirectionIsReversed(position.axisDirection);
    final down = reversed ? -offset : offset;
    // What the list can still scroll towards its top edge.
    final room = reversed
        ? position.maxScrollExtent - position.pixels
        : position.pixels - position.minScrollExtent;
    final toSheet = down < 0 ? down : math.max(0.0, down - math.max(0, room));
    final list = position.context.notificationContext;
    final rest = down - sheet._drag(toSheet, list: list);
    if (rest == 0) return 0;
    if (room > 0) sheet._scrolledFirst = true;
    return super.applyPhysicsToUserOffset(position, reversed ? -rest : rest);
  }

  @override
  Simulation? createBallisticSimulation(
    ScrollMetrics position,
    double velocity,
  ) => sheet._listHoldsSheet
      ? null
      : super.createBallisticSimulation(position, velocity);
}

class _SheetHeight extends SingleChildRenderObjectWidget {
  const _SheetHeight({required this.onHeight, required super.child});

  final ValueChanged<double> onHeight;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderSheetHeight(onHeight);

  @override
  void updateRenderObject(
    BuildContext context,
    _RenderSheetHeight renderObject,
  ) => renderObject.onHeight = onHeight;
}

class _RenderSheetHeight extends RenderProxyBox {
  _RenderSheetHeight(this.onHeight);

  ValueChanged<double> onHeight;

  @override
  void performLayout() {
    super.performLayout();
    onHeight(size.height);
  }
}
