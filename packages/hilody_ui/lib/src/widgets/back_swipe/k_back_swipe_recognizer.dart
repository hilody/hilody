import 'package:flutter/gestures.dart';

/// The horizontal drag that leaves a sub-page from the left edge.
///
/// - Touch and stylus only, one pointer at a time (a second finger is
///   refused while one is tracked).
/// - Accepts only a rightward move past the device touch slop (the same
///   distance rows and scrollables use, so a tie goes to whoever entered the
///   arena first) that is at least as long as it is tall. A leftward move never
///   accepts, so a row swipe to the left or a shelf starting in the zone still
///   works.
/// - Alone in the arena a touch does not start a drag; it has to cross the
///   threshold first.
/// - A cancelled pointer ends the drag with [endedByCancel] true and no
///   velocity worth acting on, so the owner can tell it from a release.
class KBackSwipeRecognizer extends HorizontalDragGestureRecognizer {
  KBackSwipeRecognizer({super.debugOwner})
    : super(
        supportedDevices: const {
          PointerDeviceKind.touch,
          PointerDeviceKind.stylus,
          PointerDeviceKind.invertedStylus,
        },
      ) {
    onlyAcceptDragOnThreshold = true;
  }

  int? _pointer;
  Offset _start = Offset.zero;
  Offset _position = Offset.zero;
  bool _cancelled = false;

  /// True when the drag that just ended was cut off by a pointer cancel.
  bool get endedByCancel => _cancelled;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      _pointer == null && super.isPointerAllowed(event);

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _pointer = event.pointer;
    _start = event.position;
    _position = event.position;
    _cancelled = false;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer == _pointer) {
      _position = event.position;
      if (event is PointerCancelEvent) _cancelled = true;
    }
    super.handleEvent(event);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {
    super.didStopTrackingLastPointer(pointer);
    _pointer = null;
  }

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) {
    if (globalDistanceMoved <= (deviceTouchSlop ?? kTouchSlop)) return false;
    return globalDistanceMoved >= (_position - _start).dy.abs();
  }
}
