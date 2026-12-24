import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'k_slider_gestures.dart';

/// A surface that owns its touches: a press on [child] wins the gesture arena
/// at once, so no scroll view or sheet moves with it. One pointer at a time,
/// primary button only. Positions are local to [child].
///
/// Every press ends with exactly one of [onEnd] or [onCancel] (the system took
/// the pointer), except when the widget leaves the tree first.
class KDragArea extends StatefulWidget {
  const KDragArea({
    super.key,
    required this.child,
    required this.onStart,
    required this.onEnd,
    this.onUpdate,
    this.onCancel,
    this.onDoubleTap,
  });

  final Widget child;
  final void Function(Offset position, PointerDeviceKind kind) onStart;
  final ValueChanged<Offset>? onUpdate;
  final VoidCallback onEnd;

  /// Null treats a cancelled press like a release.
  final VoidCallback? onCancel;

  /// A second press shortly after a tap. It replaces [onStart] and [onEnd]
  /// for that press.
  final VoidCallback? onDoubleTap;

  @override
  State<KDragArea> createState() => _KDragAreaState();
}

class _KDragAreaState extends State<KDragArea> {
  int? _pointer;
  Offset _down = Offset.zero;
  bool _moved = false;

  /// Runs while a tap can still become a double tap.
  Timer? _tap;

  @override
  void dispose() {
    _tap?.cancel();
    super.dispose();
  }

  void _onDown(PointerDownEvent e) {
    if (_pointer != null || e.buttons != kPrimaryButton) return;
    if (widget.onDoubleTap != null && (_tap?.isActive ?? false)) {
      _tap!.cancel();
      widget.onDoubleTap!();
      return;
    }
    _pointer = e.pointer;
    _down = e.localPosition;
    _moved = false;
    widget.onStart(e.localPosition, e.kind);
  }

  void _onMove(PointerMoveEvent e) {
    if (e.pointer != _pointer) return;
    if ((e.localPosition - _down).distance > kPrecisePointerPanSlop) {
      _moved = true;
    }
    widget.onUpdate?.call(e.localPosition);
  }

  void _onUp(PointerUpEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    _tap?.cancel();
    if (!_moved) _tap = Timer(kDoubleTapTimeout, () {});
    widget.onEnd();
  }

  void _onCancel(PointerCancelEvent e) {
    if (e.pointer != _pointer) return;
    _pointer = null;
    (widget.onCancel ?? widget.onEnd)();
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
            (_) {},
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
