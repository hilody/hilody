import 'package:material_ui/material_ui.dart';

import '../tokens/k_shape.dart';
import 'media/cover_tint_background.dart';

/// The colours of the playing cover for a floating block: [palette] and
/// [loading] as in [CoverTintBackground].
typedef KFloatingTint = ({List<Color>? palette, bool loading});

/// Surface of a block that floats above a page: the mobile dock's bottom bar,
/// mini player and docked selection panel. The one place that decides the
/// look: `surfaceContainerHigh`, a soft shadow (offset 0 / 2, blur 10, the
/// scheme's shadow colour at 16 %) and no Material elevation. With a [tint]
/// the surface carries the cover's gradient ([CoverTintBackground]) at
/// [tintStrength]; without colours it looks as without one.
///
/// The [Material] under [child] keeps ink, the text style and hit testing
/// working. Its shape absorbs a touch inside [borderRadius]; a touch in a cut
/// corner or on the shadow goes to what is below the block.
class KFloatingBlock extends StatelessWidget {
  const KFloatingBlock({
    super.key,
    required this.borderRadius,
    required this.child,
    this.clipBehavior = Clip.none,
    this.tint,
  });

  /// Null for a flat block.
  final KFloatingTint? tint;

  /// How much of the cover's colour a [tint] shows: lighter than Now Playing
  /// (1), as a small block between flat surfaces looks heavier than a page.
  /// Whatever continues the block's ground (the panel's veil) uses it too.
  static const double tintStrength = 0.35;

  /// Opacity of the shadow colour.
  static const double shadowAlpha = 0.16;
  static const Offset shadowOffset = Offset(0, 2);
  static const double shadowBlur = 10;

  final BorderRadius borderRadius;
  final Widget child;

  /// How [child] is cut to the shape. [Clip.none] lets it paint outside
  /// (the mini player's seek thumb hangs over the card edge).
  final Clip clipBehavior;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = this.tint;
    final material = Material(
      // Over a tint the ground is behind: ink stays on top of it.
      color: tint == null ? scheme.surfaceContainerHigh : Colors.transparent,
      elevation: 0,
      shape: KShape.of(borderRadius),
      clipBehavior: clipBehavior,
      child: child,
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: scheme.shadow.withValues(alpha: shadowAlpha),
            offset: shadowOffset,
            blurRadius: shadowBlur,
          ),
        ],
      ),
      child: tint == null
          ? material
          : Stack(
              fit: StackFit.passthrough,
              clipBehavior: Clip.none,
              children: [
                // The ground alone is cut: [child] may paint outside. Touches
                // are the Material's, so a cut corner takes none.
                Positioned.fill(
                  child: IgnorePointer(
                    child: ClipRRect(
                      borderRadius: borderRadius,
                      child: CoverTintBackground(
                        palette: tint.palette,
                        loading: tint.loading,
                        strength: tintStrength,
                        base: scheme.surfaceContainerHigh,
                        child: const SizedBox.expand(),
                      ),
                    ),
                  ),
                ),
                material,
              ],
            ),
    );
  }
}
