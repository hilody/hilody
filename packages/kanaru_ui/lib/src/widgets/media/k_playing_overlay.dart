import 'package:material_ui/material_ui.dart';

import '../k_equalizer_icon.dart';
import 'k_play_mark.dart';

/// Over the cover of the playing track: a 45 % `scrim` with a white equalizer
/// (bars while [playing], the play glyph while paused). Fills its parent and
/// follows [radius]. It reads no provider: the caller passes the state.
class KPlayingOverlay extends StatelessWidget {
  const KPlayingOverlay({super.key, required this.mark, required this.radius});

  final KPlayMark mark;
  final BorderRadiusGeometry radius;

  static const double scrimAlpha = 0.45;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: scheme.scrim.withValues(alpha: scrimAlpha),
        borderRadius: radius,
      ),
      child: Center(
        child: KEqualizerIcon(mark: mark, color: Colors.white),
      ),
    );
  }
}
