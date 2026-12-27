import 'package:material_ui/material_ui.dart';

/// A layer that something slides over. Keeps the exact same widgets in the tree
/// whether it is covered or not, so its pages keep their state; [up] disables
/// its heroes and [covered] takes it offstage (no paint, tickers, focus or
/// semantics).
class KCoveredLayer extends StatelessWidget {
  const KCoveredLayer({
    super.key,
    required this.up,
    required this.covered,
    this.showsAround = false,
    required this.child,
  });

  final bool up;
  final bool covered;

  /// What covers this layer is narrower than the window: keep it painted
  /// (still without focus, semantics and tickers).
  final bool showsAround;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return HeroMode(
      enabled: !up,
      child: Offstage(
        offstage: covered && !showsAround,
        child: TickerMode(
          enabled: !covered,
          child: ExcludeFocus(
            excluding: covered,
            child: ExcludeSemantics(excluding: covered, child: child),
          ),
        ),
      ),
    );
  }
}
