import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import '../../tokens/k_shape.dart';
import '../k_covered_layer.dart';
import '../k_floating_block.dart';

/// A page on its way between the whole window ([m] 0) and [place] ([m] 1), its
/// top edge at [top]. The page is laid out at [size] and only clipped and
/// moved. Goes in a [Stack].
class KMorphFrame extends StatelessWidget {
  const KMorphFrame({
    super.key,
    required this.size,
    required this.place,
    required this.top,
    required this.m,
    required this.full,
    this.hidden = false,
    this.gapFrom = 0,
    this.icon,
    required this.child,
  });

  final Size size;
  final Rect place;
  final double top;
  final double m;

  /// At rest over the window: no clip, no shadow, takes touches.
  final bool full;

  /// At rest in [place]: the page stays in the tree, offstage.
  final bool hidden;

  /// The [top] at which the status bar gap is still open.
  final double gapFrom;

  /// Drawn on the page as it nears [place].
  final Widget? icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    double ramp(double value, double over) => (value / over).clamp(0.0, 1.0);
    final frame = Rect.fromLTRB(
      lerpDouble(0, place.left, m)!,
      top,
      lerpDouble(size.width, place.right, m)!,
      top + lerpDouble(size.height, place.height, m)!,
    );
    final radius = KRadius.floating.topLeft.x;
    // At rest the corners are the place's: round for a square one.
    final rest = place.shortestSide / 2;
    final corners = BorderRadius.vertical(
      top: Radius.circular(lerpDouble(radius * ramp(top, 48), rest, m)!),
      bottom: Radius.circular(rest * m),
    );
    final veil = 1 - ramp(0.88 - m, 0.4);
    final copy = ramp(m - 0.65, 0.3);
    final icon = this.icon;
    return Positioned.fromRect(
      rect: frame,
      child: IgnorePointer(
        ignoring: !full,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: corners,
            boxShadow: [
              if (!hidden && !full)
                BoxShadow.lerp(
                  BoxShadow(
                    color: scheme.shadow.withValues(
                      alpha: 0.26 * ramp(top, 24),
                    ),
                    offset: const Offset(0, -3),
                    blurRadius: 18,
                  ),
                  BoxShadow(
                    color: scheme.shadow.withValues(
                      alpha: KFloatingBlock.shadowAlpha,
                    ),
                    offset: KFloatingBlock.shadowOffset,
                    blurRadius: KFloatingBlock.shadowBlur,
                  ),
                  m,
                )!,
            ],
          ),
          child: ClipRRect(
            borderRadius: corners,
            clipBehavior: full || hidden ? Clip.none : Clip.antiAlias,
            child: Stack(
              fit: StackFit.expand,
              children: [
                KCoveredLayer(
                  up: true,
                  covered: hidden,
                  child: OverflowBox(
                    alignment: Alignment.topCenter,
                    minWidth: size.width,
                    maxWidth: size.width,
                    minHeight: size.height,
                    maxHeight: size.height,
                    // The status bar gap closes once the page leaves the top.
                    child: Transform.translate(
                      offset: Offset(
                        0,
                        -MediaQuery.paddingOf(context).top *
                            ramp(top - gapFrom, 48),
                      ),
                      child: child,
                    ),
                  ),
                ),
                // A plain colour over the page: opacity on a platform view
                // costs a layer change on every frame.
                if (!hidden && veil > 0)
                  ColoredBox(
                    color: scheme.surfaceContainerHigh.withValues(alpha: veil),
                  ),
                if (!hidden && copy > 0 && icon != null)
                  Center(
                    child: ExcludeSemantics(
                      child: Opacity(
                        opacity: copy,
                        child: Material(
                          type: MaterialType.transparency,
                          child: icon,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
