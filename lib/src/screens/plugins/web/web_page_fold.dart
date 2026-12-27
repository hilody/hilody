import 'package:flutter/widgets.dart';
import 'package:hilody_ui/hilody_ui.dart';

/// Reads which way the finger goes over [child]: up folds the bars away, down
/// brings them back. Only watches the pointer, so the page scrolls as before.
class WebPageFoldArea extends StatefulWidget {
  const WebPageFoldArea({
    super.key,
    required this.enabled,
    required this.onFold,
    required this.child,
  });

  /// Asked when a finger comes down and at each of its moves: once false, the
  /// rest of the gesture counts for nothing.
  final bool Function() enabled;
  final ValueChanged<bool> onFold;
  final Widget child;

  @override
  State<WebPageFoldArea> createState() => _WebPageFoldAreaState();
}

class _WebPageFoldAreaState extends State<WebPageFoldArea> {
  /// How far a finger goes before its direction counts.
  static const double _step = 6;

  final _down = <int>{};

  /// The one finger followed; a second one ends the gesture (zoom).
  int? _pointer;

  /// Where the current run of the finger began, and where it last was.
  Offset _from = Offset.zero, _last = Offset.zero;

  void _onDown(PointerDownEvent event) {
    _down.add(event.pointer);
    _pointer = _down.length == 1 && widget.enabled() ? event.pointer : null;
    _from = _last = event.position;
  }

  void _onMove(PointerMoveEvent event) {
    if (event.pointer != _pointer) return;
    if (!widget.enabled()) {
      _pointer = null;
      return;
    }
    final at = event.position;
    // Turned round: count afresh from the turn.
    if ((at.dy - _last.dy) * (_last.dy - _from.dy) < 0) _from = _last;
    _last = at;
    final run = at - _from;
    if (run.dx.abs() <= _step && run.dy.abs() <= _step) return;
    if (run.dy.abs() > run.dx.abs()) widget.onFold(run.dy < 0);
    _from = at;
  }

  void _onEnd(PointerEvent event) {
    _down.remove(event.pointer);
    if (_pointer == event.pointer) _pointer = null;
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: _onDown,
    onPointerMove: _onMove,
    onPointerUp: _onEnd,
    onPointerCancel: _onEnd,
    child: widget.child,
  );
}

/// Turns [folded] into an animation from 0 (bars in full) to 1 (folded), and
/// unfolds when the keyboard or a screen reader's navigation comes up.
class WebPageFold extends StatefulWidget {
  const WebPageFold({super.key, required this.folded, required this.builder});

  final ValueNotifier<bool> folded;

  /// Built again only with its parent; the parts that move listen themselves.
  final Widget Function(BuildContext context, Animation<double> fold) builder;

  @override
  State<WebPageFold> createState() => _WebPageFoldState();
}

class _WebPageFoldState extends State<WebPageFold>
    with SingleTickerProviderStateMixin {
  late final AnimationController _anim = AnimationController(
    vsync: this,
    value: widget.folded.value ? 1 : 0,
  );

  @override
  void initState() {
    super.initState();
    widget.folded.addListener(_move);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.viewInsetsOf(context).bottom > 0 ||
        MediaQuery.accessibleNavigationOf(context)) {
      widget.folded.value = false;
    }
  }

  void _move() => _anim.animateTo(
    widget.folded.value ? 1 : 0,
    duration: KMotion.duration(context, KMotion.normal),
  );

  @override
  void dispose() {
    widget.folded.removeListener(_move);
    _anim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.builder(context, _anim);
}
