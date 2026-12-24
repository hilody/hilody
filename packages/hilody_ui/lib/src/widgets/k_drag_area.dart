import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import 'k_slider_gestures.dart';

/// One press at a time across every [KDragArea] below a [KDragGroupScope].
class KDragGroup {
  Object? _owner;
  VoidCallback? _cancel;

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

  @override
  bool updateShouldNotify(KDragGroupScope old) => old.group != group;
}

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

  /// The group of the running press.
  KDragGroup? _group;

  @override
  void dispose() {
    _tap?.cancel();
    _group?._release(this);
    super.dispose();
  }

  void _onDown(PointerDownEvent e) {
    if (_pointer != null || e.buttons != kPrimaryButton) return;
    final group = context
        .getInheritedWidgetOfExactType<KDragGroupScope>()
        ?.group;
    if (group != null && !group._claim(this, _taken)) return;
    _group = group;
    if (widget.onDoubleTap != null && (_tap?.isActive ?? false)) {
      _tap!.cancel();
      _release();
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
    _release();
    _tap?.cancel();
    if (!_moved) _tap = Timer(kDoubleTapTimeout, () {});
    widget.onEnd();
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
