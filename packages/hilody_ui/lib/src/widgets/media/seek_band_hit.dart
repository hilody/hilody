import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

/// Takes pointers on a band only ([onBand]), and lets them through to what
/// lies under.
class SeekBandHit extends SingleChildRenderObjectWidget {
  const SeekBandHit({
    super.key,
    required this.onBand,
    required this.onPointer,
    required Widget super.child,
  });

  final bool Function(Offset local) onBand;
  final void Function(PointerEvent event) onPointer;

  @override
  RenderObject createRenderObject(BuildContext context) =>
      _RenderBandHit(onBand, onPointer);

  @override
  void updateRenderObject(BuildContext context, RenderObject renderObject) {
    (renderObject as _RenderBandHit)
      ..onBand = onBand
      ..onPointer = onPointer;
  }
}

class _RenderBandHit extends RenderProxyBox {
  _RenderBandHit(this.onBand, this.onPointer);

  bool Function(Offset local) onBand;
  void Function(PointerEvent event) onPointer;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position) || !onBand(position)) return false;
    hitTestChildren(result, position: position);
    result.add(BoxHitTestEntry(this, position));
    return false;
  }

  @override
  void handleEvent(PointerEvent event, BoxHitTestEntry entry) =>
      onPointer(event);
}

/// A drag that is taken only when it starts out along the track, decided
/// before any other recognizer reaches its own slop.
class AlongDragRecognizer extends PanGestureRecognizer {
  late bool Function(Offset delta) runsAlong;

  /// Whether no finger is on the band yet.
  late bool Function() isFree;

  Offset _origin = Offset.zero;
  bool _decided = false;

  /// Only [handleEvent] accepts: the inherited pan adds up the whole way of the
  /// finger, so one that trembles in place would get there.
  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) => false;

  @override
  bool isPointerAllowed(PointerEvent event) =>
      isFree() && event is PointerDownEvent && super.isPointerAllowed(event);

  /// The inherited one rejects the finger already being followed.
  @override
  void handleNonAllowedPointer(PointerDownEvent event) {}

  @override
  void addAllowedPointer(PointerDownEvent event) {
    _origin = event.position;
    _decided = false;
    super.addAllowedPointer(event);
  }

  @override
  void handleEvent(PointerEvent event) {
    if (!_decided && event is PointerMoveEvent) {
      final delta = event.position - _origin;
      // The full slop, so a wobbling tap stays a tap. The band is first on the
      // pointer's route, so this still decides ahead of the drags under it.
      if (delta.distance > computeHitSlop(event.kind, gestureSettings)) {
        _decided = true;
        if (runsAlong(delta)) {
          resolve(GestureDisposition.accepted);
        } else {
          resolve(GestureDisposition.rejected);
          stopTrackingPointer(event.pointer);
          return;
        }
      }
    }
    super.handleEvent(event);
  }
}
