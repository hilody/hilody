import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

/// What the floating dock under a page tells what rides on it: how far it has
/// folded away. The shell provides it; nothing folds where there is none.
class KDockFold extends InheritedWidget {
  const KDockFold({
    super.key,
    required this.progress,
    required this.distance,
    required this.folded,
    required this.unfold,
    required super.child,
  });

  /// 0 is the whole dock, 1 the folded one.
  final ValueListenable<double> progress;

  /// How far what sits above the dock drops when it is folded.
  final double distance;

  /// Where the dock is heading.
  final bool folded;

  /// Brings the whole dock back.
  final VoidCallback unfold;

  static KDockFold? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<KDockFold>();

  @override
  bool updateShouldNotify(KDockFold old) =>
      folded != old.folded ||
      distance != old.distance ||
      progress != old.progress;
}

/// Moves [child], which sits above the dock, down with it. A transform: the
/// layout stays.
class KDockFollow extends StatelessWidget {
  const KDockFollow({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final dock = KDockFold.maybeOf(context);
    if (dock == null) return child;
    return ValueListenableBuilder(
      valueListenable: dock.progress,
      child: child,
      builder: (context, t, child) => Transform.translate(
        offset: Offset(0, t * dock.distance),
        child: child,
      ),
    );
  }
}
