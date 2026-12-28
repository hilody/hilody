import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'dock_geometry.dart' show dockGap;
import 'mobile_player_panel.dart';

/// Moves [child], at the bottom of the dock, down off the screen as the player
/// panel opens.
class PanelSlide extends StatelessWidget {
  const PanelSlide({super.key, this.slideKey, required this.child});

  /// Key of the moving box, for tests.
  final Key? slideKey;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final progress = MobilePlayerPanel.maybeProgressOf(context);
    if (progress == null) return child;
    return AnimatedBuilder(
      animation: progress,
      child: child,
      builder: (context, child) {
        final reduced = MediaQuery.disableAnimationsOf(context);
        final t = progress.value.clamp(0.0, 1.0);
        final dy = reduced
            ? 0.0
            : t *
                  (KLayout.bottomBar +
                      dockGap +
                      MediaQuery.paddingOf(context).bottom +
                      KSpace.x6);
        return Transform.translate(
          key: slideKey,
          offset: Offset(0, dy),
          child: child,
        );
      },
    );
  }
}
