import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';

/// Pointer recogniser of the fast-scroll thumb. It takes the pointer the
/// moment it lands (like an eager recogniser), so a horizontal drag that an
/// ancestor listens for (tab swipe, back swipe) cannot win while the finger
/// is on the thumb. It tells a tap from a drag by its own distance.
class KFastScrollThumbRecognizer extends OneSequenceGestureRecognizer {
  KFastScrollThumbRecognizer({super.debugOwner});

  /// Distance in logical pixels after which a touch is a drag, not a tap.
  static const double dragSlop = 4;

  VoidCallback? onDown;
  VoidCallback? onDragStart;

  /// Vertical distance from where the finger landed.
  ValueChanged<double>? onDragUpdate;

  /// The finger left: [dragged] tells a drag from a tap; [cancelled] when the
  /// system took the pointer away (no tap then).
  void Function({required bool dragged, required bool cancelled})? onEnd;

  int? _pointer;
  Offset _origin = Offset.zero;
  bool _dragged = false;

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _origin = event.position;
    _dragged = false;
    startTrackingPointer(event.pointer, event.transform);
    resolve(GestureDisposition.accepted);
    onDown?.call();
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      if (!_dragged && (event.position - _origin).distance > dragSlop) {
        _dragged = true;
        onDragStart?.call();
      }
      if (_dragged) onDragUpdate?.call(event.position.dy - _origin.dy);
    } else if (event is PointerUpEvent) {
      _end(cancelled: false);
    } else if (event is PointerCancelEvent) {
      _end(cancelled: true);
    }
  }

  void _end({required bool cancelled}) {
    final pointer = _pointer;
    if (pointer == null) return;
    _pointer = null;
    stopTrackingPointer(pointer);
    onEnd?.call(dragged: _dragged, cancelled: cancelled);
  }

  @override
  void rejectGesture(int pointer) {
    // Never lost in practice (accepted at once), but a pointer taken away
    // must still release the held state.
    if (pointer == _pointer) _end(cancelled: true);
    super.rejectGesture(pointer);
  }

  @override
  void dispose() {
    _pointer = null;
    super.dispose();
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  String get debugDescription => 'fast scroll thumb';
}
