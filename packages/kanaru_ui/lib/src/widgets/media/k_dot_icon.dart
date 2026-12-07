import 'package:material_ui/material_ui.dart';

import '../../tokens/k_icon_size.dart';

const double _kDot = 7;
const double _kHeldAlpha = 0.70;

/// A 24 dp icon with a 7 dp dot at its top right corner: "something is on and
/// running" (the sleep timer, while it counts).
///
/// Icon and dot are `primary`; [held] turns both to `onSurfaceVariant` at
/// 70 % (the thing is switched on but paused). It assumes nothing about where
/// it sits: no tile, no padding, and no colour of its own beyond those two.
/// The dot hangs 1 dp over the top and 2 dp past the right edge of the icon
/// box, so give it room. Decorative: it
/// adds no semantics, the owner names the state.
class KDotIcon extends StatelessWidget {
  const KDotIcon({super.key, required this.icon, this.held = false});

  /// Side of the icon box.
  static const double size = KIconSize.md;

  /// Diameter of the dot.
  static const double dotSize = _kDot;

  final IconData icon;

  /// Paused: `onSurfaceVariant` at 70 % instead of `primary`.
  final bool held;

  @visibleForTesting
  static const dotKey = ValueKey('k-dot-icon-dot');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = held
        ? scheme.onSurfaceVariant.withValues(alpha: _kHeldAlpha)
        : scheme.primary;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          clipBehavior: Clip.none,
          children: [
            Center(
              child: Icon(icon, size: size, color: accent),
            ),
            PositionedDirectional(
              top: -1,
              end: -2,
              child: DecoratedBox(
                key: dotKey,
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
                child: const SizedBox.square(dimension: _kDot),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
