import 'package:flutter/gestures.dart';
import 'package:flutter/foundation.dart';

/// How a finger or mouse drag on a [KSlider] behaves.
enum KSliderDrag {
  /// As Material: the thumb follows the pointer, a tap jumps there. A mouse
  /// wheel steps the value; a trackpad swipe belongs to the page.
  normal,

  /// For sheets: a drag starting on the slider, in any direction, only moves
  /// the value (by its horizontal position). No enclosing draggable sheet or
  /// scroll view moves with it. A tap sets the value.
  exclusive,

  /// For a bar inside a scrolling page: only a sideways drag changes the
  /// value, counted from where it stood (or from `stepFrom`). A tap changes
  /// nothing; a vertical drag belongs to the page.
  relativeSideways,
}

/// Size of the thumb and of the touch box: [regular] for sheets, [compact] for
/// a bar, [dense] for a dropdown panel.
enum KSliderDensity {
  /// Thumb 20, touch box 48 tall.
  regular(10, 48),

  /// Thumb 12; the box fills the height its parent gives (at least 24).
  compact(6, 24),

  /// Thumb 20 in a 24 tall box: a slider inside a dropdown panel, where the
  /// rows are 40 dp and a 48 dp box would break the rhythm.
  dense(10, 24);

  const KSliderDensity(this.thumbRadius, this.touchHeight);

  /// Radius of the thumb in dp.
  final double thumbRadius;

  /// Height of the press area; for [compact] the least height.
  final double touchHeight;
}

/// Wins the gesture arena on pointer down and reports the pointer itself, so
/// no ancestor drag (a sheet, a scroll view) can take the gesture away.
///
/// Every pointer that lands is claimed, so a second finger cannot hand the
/// gesture to the sheet; only the first one is reported. When it lifts, the
/// gesture ends once; the other fingers do nothing until a new first finger
/// lands. A trackpad swipe is claimed too (the owner steps from its own
/// listener). Primary button only.
class KClaimingPointerRecognizer extends OneSequenceGestureRecognizer {
  KClaimingPointerRecognizer({
    required this.onDown,
    required this.onMove,
    required this.onEnd,
  }) : super(allowedButtonsFilter: (buttons) => buttons == kPrimaryButton);

  /// First contact, in the slider's local coordinates.
  final ValueChanged<Offset> onDown;
  final ValueChanged<Offset> onMove;

  /// The reported pointer lifted or was cancelled.
  final VoidCallback onEnd;

  /// Leaves the pointers it refuses to the others; null claims every one.
  bool Function(PointerDownEvent event)? allow;

  int? _primary;

  @override
  bool isPointerAllowed(PointerDownEvent event) =>
      (allow?.call(event) ?? true) && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    startTrackingPointer(event.pointer, event.transform);
    resolve(GestureDisposition.accepted);
    if (_primary != null) return;
    _primary = event.pointer;
    onDown(event.localPosition);
  }

  @override
  void addAllowedPointerPanZoom(PointerPanZoomStartEvent event) {
    super.addAllowedPointerPanZoom(event);
    startTrackingPointer(event.pointer, event.transform);
    resolve(GestureDisposition.accepted);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event is PointerMoveEvent) {
      if (event.pointer == _primary) onMove(event.localPosition);
    } else if (event is PointerUpEvent ||
        event is PointerCancelEvent ||
        event is PointerPanZoomEndEvent) {
      _release(event.pointer);
    }
  }

  void _release(int pointer) {
    stopTrackingPointer(pointer);
    if (pointer != _primary) return;
    _primary = null;
    onEnd();
  }

  @override
  void rejectGesture(int pointer) => _release(pointer);

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'claiming pointer';
}

/// Movement in dp a mouse, stylus or trackpad needs before its direction is
/// judged; below it the jitter of a press is not a direction.
@visibleForTesting
const precisePointerDecisionDistance = 6.0;

/// The sideways drag of a [KSliderDrag.relativeSideways] slider. It decides
/// once per pointer, when that pointer's own movement (from its deltas, so a
/// trackpad swipe and a second finger count by themselves) passes the touch
/// slop: more vertical than sideways, and the pointer is refused until it
/// lifts, so an up or down swipe never changes the value, also on a page with
/// nothing to scroll, and one that turns back or sideways later stays refused.
class KSidewaysDragRecognizer extends HorizontalDragGestureRecognizer {
  KSidewaysDragRecognizer({super.debugOwner});

  final _moved = <int, Offset>{};
  final _decided = <int>{};
  final _vertical = <int>{};
  int? _last;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _moved[event.pointer] = Offset.zero;
    super.addAllowedPointer(event);
  }

  @override
  void addAllowedPointerPanZoom(PointerPanZoomStartEvent event) {
    _moved[event.pointer] = Offset.zero;
    super.addAllowedPointerPanZoom(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    final pointer = event.pointer;
    final delta = switch (event) {
      PointerMoveEvent() => event.delta,
      PointerPanZoomUpdateEvent() => event.panDelta,
      _ => Offset.zero,
    };
    final moved = (_moved[pointer] ?? Offset.zero) + delta;
    _moved[pointer] = moved;
    _last = pointer;
    if (!_decided.contains(pointer) &&
        moved.distance > _decisionDistance(event.kind)) {
      _decided.add(pointer);
      if (moved.dy.abs() > moved.dx.abs()) _vertical.add(pointer);
    }
    super.handleEvent(event);
  }

  /// Distance after which the direction is decided. Touch uses the device
  /// slop. A mouse, stylus or trackpad has a 1 px accept slop, far too small
  /// to judge a direction: one jittery pixel up or down would refuse the whole
  /// sideways drag, so it waits for [precisePointerDecisionDistance].
  double _decisionDistance(PointerDeviceKind kind) => switch (kind) {
    PointerDeviceKind.touch => gestureSettings?.touchSlop ?? kTouchSlop,
    _ => precisePointerDecisionDistance,
  };

  @override
  void didStopTrackingLastPointer(int pointer) {
    super.didStopTrackingLastPointer(pointer);
    _moved.clear();
    _decided.clear();
    _vertical.clear();
    _last = null;
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    final moved = _moved[_last] ?? Offset.zero;
    return !_vertical.contains(_last) &&
        super.hasSufficientGlobalDistanceToAccept(
          pointerDeviceKind,
          deviceTouchSlop,
        ) &&
        moved.dx.abs() >= moved.dy.abs();
  }
}
