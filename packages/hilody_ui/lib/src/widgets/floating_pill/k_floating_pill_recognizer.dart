import 'dart:async';

import 'package:flutter/gestures.dart';

import '../../tokens/k_motion.dart';

/// The one recognizer of a floating pill: taps, the hold on the cover and the
/// drag from anywhere, buttons included.
///
/// A drag wins the arena at [KPillFeel.dragSlop], before a button's own tap
/// slop, so a button never fires for a touch that dragged. One finger at a
/// time: any other one is swallowed.
class KPillRecognizer extends OneSequenceGestureRecognizer {
  KPillRecognizer({super.debugOwner});

  /// True for a touch the drag leaves to the system (its edge gesture areas).
  late bool Function(PointerDownEvent event) leavesDrag;

  /// True for a touch that may become a hold.
  late bool Function(PointerDownEvent event) holdable;

  late void Function() onDown;

  /// The total movement since the touch down, from the first drag event on:
  /// the slop is not lost.
  late void Function(Offset total) onDrag;

  /// The release speed in px/s.
  late void Function(Offset velocity) onDragEnd;

  /// A touch lifted without dragging; [position] is local to the pill.
  late void Function(Offset position) onTap;
  late void Function() onHold;

  /// The touch ended with nothing to do.
  late void Function() onCancel;

  int? _pointer;
  Offset _start = Offset.zero;
  Offset _local = Offset.zero;
  bool _dragging = false;
  bool _edge = false;
  Duration? _downAt;
  final _samples = <(Duration, Offset)>[];
  Timer? _hold;

  @override
  String get debugDescription => 'floating pill';

  @override
  void addAllowedPointer(PointerDownEvent event) {
    if (event.buttons != kPrimaryButton) return;
    if (_pointer != null) {
      startTrackingPointer(event.pointer);
      resolvePointer(event.pointer, GestureDisposition.accepted);
      stopTrackingPointer(event.pointer);
      return;
    }
    super.addAllowedPointer(event);
    _pointer = event.pointer;
    _start = event.position;
    _local = event.localPosition;
    _dragging = false;
    _edge = leavesDrag(event);
    _downAt = event.timeStamp;
    _samples
      ..clear()
      ..add((event.timeStamp, event.position));
    onDown();
    if (holdable(event)) {
      _hold = Timer(KPillFeel.hold, () {
        resolve(GestureDisposition.accepted);
        _finish();
        onHold();
      });
    }
  }

  @override
  void handleEvent(PointerEvent event) {
    if (event.pointer != _pointer) return;
    if (event is PointerMoveEvent) {
      final total = event.position - _start;
      _samples.add((event.timeStamp, event.position));
      while (_samples.length > 2 &&
          event.timeStamp - _samples.first.$1 > KPillFeel.velocityWindow) {
        _samples.removeAt(0);
      }
      if (!_dragging) {
        if (total.distance < KPillFeel.dragSlop) return;
        _hold?.cancel();
        if (_edge) {
          cancel();
          return;
        }
        _dragging = true;
        resolve(GestureDisposition.accepted);
      }
      onDrag(total);
    } else if (event is PointerUpEvent) {
      final dragged = _dragging;
      final velocity = _velocity(event.timeStamp);
      final local = _local;
      _finish();
      if (dragged) {
        onDragEnd(velocity);
      } else {
        resolvePointer(event.pointer, GestureDisposition.rejected);
        onTap(local);
      }
    } else if (event is PointerCancelEvent) {
      cancel();
    }
  }

  Offset _velocity(Duration up) {
    final (firstAt, first) = _samples.first;
    final (lastAt, last) = _samples.last;
    final seconds = (lastAt - firstAt).inMicroseconds / 1e6;
    if (seconds <= 0 || up - lastAt > KPillFeel.stillAfter) return Offset.zero;
    return (last - first) / seconds;
  }

  /// Drops the touch in progress, if any.
  void cancel() {
    if (_pointer == null) return;
    resolve(GestureDisposition.rejected);
    _finish();
    onCancel();
  }

  void _finish() {
    final pointer = _pointer;
    _pointer = null;
    _hold?.cancel();
    _hold = null;
    _dragging = false;
    if (pointer != null) stopTrackingPointer(pointer);
  }

  @override
  void rejectGesture(int pointer) {
    // Another recognizer (a button held long) took the touch.
    if (pointer == _pointer) {
      _finish();
      onCancel();
    }
    super.rejectGesture(pointer);
  }

  @override
  void didStopTrackingLastPointer(int pointer) {}

  @override
  void dispose() {
    _hold?.cancel();
    super.dispose();
  }
}
