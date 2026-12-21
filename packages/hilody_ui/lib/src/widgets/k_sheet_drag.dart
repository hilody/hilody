import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../tokens/k_motion.dart';
import 'k_busy_modal_scope.dart';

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

class _KSheetDragState extends State<KSheetDrag> {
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

  /// Whether the running drag comes from a list, and how many fingers are down.
  bool _fromList = false;
  int _pointers = 0;

  /// Outdates the callback of a spring the finger caught or a newer one.
  int _settle = 0;

  BottomSheet? get _sheet =>
      context.findAncestorWidgetOfExactType<BottomSheet>();

  bool get _canDrag {
    final controller = _sheet?.animationController;
    return widget.enabled &&
        _height > 0 &&
        controller != null &&
        controller.status != AnimationStatus.reverse &&
        !KBusyModalScope.of(context) &&
        (ModalRoute.of(context)?.isCurrent ?? false);
  }

  /// True while a list holds the sheet away from its place.
  bool get _listHoldsSheet =>
      _dragging && _fromList && (_sheet?.animationController?.value ?? 1) < 1;

  /// Moves the sheet by a finger delta (down is positive) and returns the part
  /// it used. Going up only takes back what the sheet has moved down.
  double _drag(double down, {required bool fromList}) {
    if (down == 0 || !_canDrag) return 0;
    final sheet = _sheet!;
    final controller = sheet.animationController!;
    final used = down < 0
        ? math.max(down, -(1 - controller.value) * _height)
        : down;
    if (used == 0) return 0;
    if (!_dragging) {
      _dragging = true;
      _fromList = fromList;
      _settle++;
      controller.stop();
      // Unbinds the sheet from its entry curve: it follows the finger 1:1.
      sheet.onDragStart?.call(DragStartDetails());
    }
    controller.value -= used / _height;
    return used;
  }

  /// Ends the drag once; [velocity] is in dp/s, down is positive.
  void _release(double velocity) {
    if (!_dragging) return;
    _dragging = false;
    if (!_canDrag) return _springBack(0);
    final sheet = _sheet!;
    final shift = (1 - sheet.animationController!.value) * _height;
    final close =
        shift > _height / 2 ||
        (shift >= KSheetDrag.flingMinDistance &&
            velocity > KSheetDrag.flingVelocity);
    if (!close) return _springBack(velocity);
    sheet.onDragEnd?.call(DragEndDetails(), isClosing: true);
    // Not maybePop: a body with its own Back levels (folder picker) would go
    // one level up instead of closing.
    Navigator.of(context).pop();
  }

  void _springBack(double velocity) {
    final controller = _sheet?.animationController;
    // A route popped under the finger is already leaving: leave it alone.
    if (controller == null || ModalRoute.of(context)?.isActive != true) return;
    final settle = ++_settle;
    KSpring.animateTo(
      context,
      controller,
      1,
      KSpring.snappy,
      velocity: -velocity / _height,
    ).whenCompleteOrCancel(() {
      if (!mounted || settle != _settle) return;
      _sheet?.onDragEnd?.call(DragEndDetails(), isClosing: false);
    });
  }

  bool _onScrollEnd(ScrollEndNotification notification) {
    if (_fromList) {
      _release(notification.dragDetails?.velocity.pixelsPerSecond.dy ?? 0);
    }
    return false;
  }

  void _pointerGone(PointerEvent _) {
    _pointers = math.max(0, _pointers - 1);
    if (_pointers > 0) return;
    // A list replaced under the finger (loading finished) never reports its
    // end. Runs after the recognizers, which bring the real velocity.
    scheduleMicrotask(() {
      if (mounted && _pointers == 0) _release(0);
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (KBusyModalScope.of(context) && _dragging) {
      _dragging = false;
      // Moving the route animation rebuilds the barrier: not during build.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_dragging) _springBack(0);
      });
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _pointers++,
    onPointerUp: _pointerGone,
    onPointerCancel: _pointerGone,
    child: NotificationListener<ScrollEndNotification>(
      onNotification: _onScrollEnd,
      child: _SheetHeight(
        onHeight: (height) => _height = height,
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
                        _drag(details.primaryDelta ?? 0, fromList: false);
                      }
                      ..onEnd = (details) {
                        if (!_fromList) _release(details.primaryVelocity ?? 0);
                      },
                  ),
          },
          child: ScrollConfiguration(
            behavior: ScrollConfiguration.of(context)
                .copyWith(overscroll: false, physics: _physics),
            child: widget.child,
          ),
        ),
      ),
    ),
  );
}

/// Splits a finger delta between a vertical list and the sheet. Only a finger
/// reaches [applyPhysicsToUserOffset]: flings, the mouse wheel and jumps to a
/// row never move the sheet.
class _SheetScrollPhysics extends ScrollPhysics {
  const _SheetScrollPhysics(this.sheet, {super.parent});

  final _KSheetDragState sheet;

  @override
  _SheetScrollPhysics applyTo(ScrollPhysics? ancestor) =>
      _SheetScrollPhysics(sheet, parent: buildParent(ancestor));

  /// A list inside another vertical list never drags the sheet; one inside a
  /// horizontal pager does.
  static bool _isNested(ScrollMetrics position) {
    if (position is! ScrollPosition) return false;
    var outer = position.context.storageContext
        .findAncestorStateOfType<ScrollableState>();
    while (outer != null) {
      if (axisDirectionToAxis(outer.axisDirection) == Axis.vertical) {
        return true;
      }
      outer = outer.context.findAncestorStateOfType<ScrollableState>();
    }
    return false;
  }

  @override
  double applyPhysicsToUserOffset(ScrollMetrics position, double offset) {
    if (position.axis != Axis.vertical || _isNested(position)) {
      return super.applyPhysicsToUserOffset(position, offset);
    }
    final reversed = axisDirectionIsReversed(position.axisDirection);
    final down = reversed ? -offset : offset;
    // What the list can still scroll towards its top edge.
    final room = reversed
        ? position.maxScrollExtent - position.pixels
        : position.pixels - position.minScrollExtent;
    final toSheet = down < 0 ? down : math.max(0.0, down - math.max(0, room));
    final rest = down - sheet._drag(toSheet, fromList: true);
    if (rest == 0) return 0;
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
