import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import 'k_pull_controller.dart';

/// Connects scrollable descendants (via [KPullScrollController]) to a
/// [KPullDrag] factory above them, and tracks the first active pointer's y
/// position so a list hand-over can compensate for swallowed drag slop.
class KPullScope extends StatefulWidget {
  const KPullScope({
    super.key,
    required this.onStart,
    this.pullAtEnd = false,
    this.pulling,
    required this.child,
  });

  final KPullDrag Function() onStart;
  final bool pullAtEnd;
  final ValueListenable<bool>? pulling;
  final Widget child;

  /// Nearest enclosing [KPullScopeState], without registering a dependency.
  static KPullScopeState? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_KPullScopeMarker>()?.state;

  @override
  State<KPullScope> createState() => KPullScopeState();
}

class KPullScopeState extends State<KPullScope> {
  int? _pointer;
  double? _downY;
  double? _fingerY;

  bool get pullAtEnd => widget.pullAtEnd;
  ValueListenable<bool>? get pulling => widget.pulling;
  KPullDrag start() => widget.onStart();

  /// Global y of the first active pointer when it went down, or null when no
  /// pointer is down.
  double? get downY => _downY;

  /// Current global y of that pointer, or null when no pointer is down.
  double? get fingerY => _fingerY;

  void _onDown(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _downY = event.position.dy;
    _fingerY = event.position.dy;
  }

  void _onMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    _fingerY = event.position.dy;
  }

  void _onUpOrCancel(PointerEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _downY = null;
    _fingerY = null;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onDown,
      onPointerMove: _onMove,
      onPointerUp: _onUpOrCancel,
      onPointerCancel: _onUpOrCancel,
      child: _KPullScopeMarker(state: this, child: widget.child),
    );
  }
}

class _KPullScopeMarker extends InheritedWidget {
  const _KPullScopeMarker({required this.state, required super.child});

  final KPullScopeState state;

  @override
  bool updateShouldNotify(_KPullScopeMarker oldWidget) => false;
}
