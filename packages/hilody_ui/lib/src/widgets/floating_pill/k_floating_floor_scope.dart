part of 'k_floating_floor.dart';

/// Collects what floating widgets must stay above, for everything below it.
///
/// Put it over the whole app, around both the pages and the floating layer:
/// [KFloatingFloorController.floor] is in this widget's own coordinates.
class KFloatingFloorScope extends StatefulWidget {
  const KFloatingFloorScope({super.key, required this.child});

  final Widget child;

  static KFloatingFloorController? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<_InheritedFloorScope>()?.controller;

  static KFloatingFloorController of(BuildContext context) => maybeOf(context)!;

  @override
  State<KFloatingFloorScope> createState() => _KFloatingFloorScopeState();
}

class _KFloatingFloorScopeState extends State<KFloatingFloorScope> {
  late final _controller = KFloatingFloorController._(context);

  @override
  void dispose() {
    _controller._dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      _InheritedFloorScope(controller: _controller, child: widget.child);
}

class _InheritedFloorScope extends InheritedWidget {
  const _InheritedFloorScope({required this.controller, required super.child});

  final KFloatingFloorController controller;

  @override
  bool updateShouldNotify(_InheritedFloorScope old) => false;
}

/// What the floors and covers of one [KFloatingFloorScope] add up to.
class KFloatingFloorController {
  KFloatingFloorController._(this._context);

  final BuildContext _context;
  final _floors = <Object, double>{};
  final _floor = ValueNotifier<double?>(null);
  final _covered = ValueNotifier(false);
  int _covers = 0;
  bool _scheduled = false;
  bool _disposed = false;

  /// The highest top among the floors that count now; null when none does.
  /// Changes after the frame, never during a build or a layout.
  ValueListenable<double?> get floor => _floor;

  /// Something that is not a route lies over the page (an open menu, a
  /// suggestion list).
  ValueListenable<bool> get covered => _covered;

  /// Counts one such cover until the returned callback is called.
  VoidCallback cover() {
    _covers++;
    _publish();
    var released = false;
    return () {
      if (released) return;
      released = true;
      _covers--;
      _publish();
    };
  }

  void _report(Object source, double? top) {
    if (top == null) {
      if (_floors.remove(source) == null) return;
    } else {
      if (_floors[source] == top) return;
      _floors[source] = top;
    }
    _publish();
  }

  void _publish() {
    if (_disposed) return;
    final scheduler = SchedulerBinding.instance;
    if (scheduler.schedulerPhase == SchedulerPhase.postFrameCallbacks) {
      _apply();
    } else if (!_scheduled) {
      _scheduled = true;
      scheduler.addPostFrameCallback((_) => _apply());
      scheduler.ensureVisualUpdate();
    }
  }

  void _apply() {
    _scheduled = false;
    if (_disposed) return;
    _floor.value = _floors.isEmpty
        ? null
        : _floors.values.reduce((a, b) => a < b ? a : b);
    _covered.value = _covers > 0;
  }

  void _dispose() {
    _disposed = true;
    _floor.dispose();
    _covered.dispose();
  }
}
