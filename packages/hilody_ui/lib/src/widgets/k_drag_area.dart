import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'k_slider_gestures.dart';

/// One press at a time across every [KDragArea] below a [KDragGroupScope].
class KDragGroup {
  Object? _owner;
  VoidCallback? _cancel;

  /// A press runs on one of the surfaces.
  bool get busy => _owner != null;

  bool _claim(Object owner, VoidCallback cancel) {
    if (_owner != null) return false;
    _owner = owner;
    _cancel = cancel;
    return true;
  }

  void _release(Object owner) {
    if (_owner != owner) return;
    _owner = null;
    _cancel = null;
  }

  /// Ends the running press as if the system had taken its pointer.
  void cancel() {
    final cancel = _cancel;
    _owner = null;
    _cancel = null;
    cancel?.call();
  }
}

/// Puts the [KDragArea]s below it in [group].
class KDragGroupScope extends InheritedWidget {
  const KDragGroupScope({super.key, required this.group, required super.child});

  final KDragGroup group;

  /// The group around [context], read without listening to it.
  static KDragGroup? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<KDragGroupScope>()?.group;

  @override
  bool updateShouldNotify(KDragGroupScope old) => old.group != group;
}

/// A surface that owns its touches: a press on [child] wins the gesture arena
/// at once, so no scroll view or sheet moves with it. One pointer at a time,
/// primary button only. Positions are local to [child].
///
/// A press that stays within the touch slop of its pointer is a tap and reports
/// no update. Past it the press is a drag, to be counted from [onDragStart].
///
/// With [sidewaysTouch] a finger only takes a sideways drag: an up or down
/// swipe ends the press with [onCancel] and scrolls the page.
///
/// With [touchFrom] a finger that lands where it says no is not taken at all.
///
/// Every press ends with exactly one of [onEnd] or [onCancel] (the system took
/// the pointer), except when the widget leaves the tree first.
class KDragArea extends StatefulWidget {
  const KDragArea({
    super.key,
    required this.child,
    required this.onStart,
    required this.onEnd,
    this.onDragStart,
    this.onUpdate,
    this.onCancel,
    this.onDoubleTap,
    this.sidewaysTouch = false,
    this.touchFrom,
  });

  final Widget child;
  final void Function(Offset position, PointerDeviceKind kind) onStart;

  /// Runs once, before the first [onUpdate], with the point where the pointer
  /// left the slop: travel counted from it does not jump.
  final ValueChanged<Offset>? onDragStart;
  final ValueChanged<Offset>? onUpdate;
  final VoidCallback onEnd;

  /// Null treats a cancelled press like a release.
  final VoidCallback? onCancel;

  /// A second tap shortly after and close to the first. It runs on release,
  /// after [onEnd]. Neither press of the two may have become a drag.
  final VoidCallback? onDoubleTap;

  /// For a surface inside a scrolling page. Mouse and pen are not affected.
  final bool sidewaysTouch;

  /// Whether a finger may take the surface from this point; null is anywhere.
  /// Mouse and pen are not affected.
  final bool Function(Offset position)? touchFrom;

  @override
  State<KDragArea> createState() => _KDragAreaState();
}

class _KDragAreaState extends State<KDragArea> {
  int? _pointer;
  Offset _down = Offset.zero;
  Offset _at = Offset.zero;
  bool _moved = false;

  /// The running press may drag; a finger with [KDragArea.sidewaysTouch] has to
  /// win against the page first.
  bool _won = false;

  /// The running press left the slop: no tap any more, also when it does not
  /// become a drag.
  bool _strayed = false;

  /// A sideways drag runs; it lasts until every finger has lifted, so a new
  /// finger wins at once.
  bool _sideways = false;

  /// How far this pointer may wander and still tap.
  double _slop = 0;

  /// The running press may be the second tap of a double tap.
  bool _second = false;

  /// Runs while a tap can still become a double tap.
  Timer? _tap;

  /// The group of the running press.
  KDragGroup? _group;

  @override
  void dispose() {
    _tap?.cancel();
    _group?._release(this);
    super.dispose();
  }

  bool _allowed(PointerDownEvent e) =>
      e.kind != PointerDeviceKind.touch ||
      (widget.touchFrom?.call(e.localPosition) ?? true);

  void _onDown(PointerDownEvent e) {
    if (_pointer != null || e.buttons != kPrimaryButton || !_allowed(e)) return;
    final group = KDragGroupScope.maybeOf(context);
    if (group != null && !group._claim(this, _taken)) return;
    _group = group;
    _second =
        widget.onDoubleTap != null &&
        (_tap?.isActive ?? false) &&
        (e.localPosition - _down).distance <= 2 * kTouchSlop;
    _tap?.cancel();
    _slop = math.max(
      computeHitSlop(e.kind, MediaQuery.maybeGestureSettingsOf(context)),
      kPrecisePointerPanSlop,
    );
    _pointer = e.pointer;
    _down = _at = e.localPosition;
    _moved = false;
    _strayed = false;
    _won =
        _sideways ||
        !(widget.sidewaysTouch && e.kind == PointerDeviceKind.touch);
    widget.onStart(e.localPosition, e.kind);
  }

  void _onMove(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    _at = e.localPosition;
    _track();
  }

  void _track() {
    if (!_moved) {
      final travel = _at - _down;
      if (!_strayed && travel.distance <= _slop) return;
      if (!_won) {
        // Judged once, like the recognizer does.
        if (!_strayed && travel.dy.abs() > travel.dx.abs()) _taken();
        _strayed = true;
        return;
      }
      _strayed = true;
      _moved = true;
      widget.onDragStart?.call(
        _down + Offset.fromDirection(travel.direction, _slop),
      );
    }
    widget.onUpdate?.call(_at);
  }

  void _onSidewaysWon(DragStartDetails _) {
    _sideways = true;
    if (_pointer == null) return;
    _won = true;
    _track();
  }

  /// Also runs after a tap, whose press has already ended.
  void _onSidewaysLost() {
    if (_pointer != null && !_won) _taken();
  }

  void _onUp(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    _release();
    final doubleTap = _second && !_strayed;
    if (!_strayed && !doubleTap) _tap = Timer(kDoubleTapTimeout, () {});
    widget.onEnd();
    if (doubleTap) widget.onDoubleTap!();
  }

  void _onCancel(PointerCancelEvent e) {
    if (e.pointer != _pointer) return;
    _taken();
  }

  /// The system, or the group, took the running press.
  void _taken() {
    _release();
    (widget.onCancel ?? widget.onEnd)();
  }

  void _release() {
    _pointer = null;
    _group?._release(this);
    _group = null;
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    behavior: HitTestBehavior.opaque,
    excludeFromSemantics: true,
    gestures: {
      KClaimingPointerRecognizer:
          GestureRecognizerFactoryWithHandlers<KClaimingPointerRecognizer>(
            () => KClaimingPointerRecognizer(
              onDown: (_) {},
              onMove: (_) {},
              onEnd: () {},
            ),
            (recognizer) => recognizer
              ..allow = _allowed
              ..supportedDevices = widget.sidewaysTouch
                  ? (PointerDeviceKind.values.toSet()
                      ..remove(PointerDeviceKind.touch))
                  : null,
          ),
      if (widget.sidewaysTouch)
        KSidewaysDragRecognizer:
            GestureRecognizerFactoryWithHandlers<KSidewaysDragRecognizer>(
              KSidewaysDragRecognizer.new,
              (recognizer) => recognizer
                ..supportedDevices = const {PointerDeviceKind.touch}
                ..onlyAcceptDragOnThreshold = true
                ..gestureSettings = MediaQuery.maybeGestureSettingsOf(context)
                ..onStart = _onSidewaysWon
                ..onEnd = ((_) => _sideways = false)
                ..onCancel = _onSidewaysLost,
            ),
    },
    child: Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUp,
      onPointerCancel: _onCancel,
      child: widget.child,
    ),
  );
}
