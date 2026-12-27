import 'package:flutter/widgets.dart';

import 'k_floating_floor.dart';

/// Counts as a cover of the [KFloatingFloorScope] above while [active], its
/// route is on top and its tickers run: something that is not a route lies
/// over the page. Without a scope it does nothing.
class KFloatingCover extends StatefulWidget {
  const KFloatingCover({super.key, required this.active, required this.child});

  final bool active;
  final Widget child;

  @override
  State<KFloatingCover> createState() => _KFloatingCoverState();
}

class _KFloatingCoverState extends State<KFloatingCover> {
  VoidCallback? _release;

  void _set(bool on) {
    if (on) {
      _release ??= KFloatingFloorScope.maybeOf(context)?.cover();
    } else {
      _release?.call();
      _release = null;
    }
  }

  @override
  void dispose() {
    _release?.call();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _set(
      widget.active &&
          TickerMode.valuesOf(context).enabled &&
          (ModalRoute.of(context)?.isCurrent ?? true),
    );
    return widget.child;
  }
}
