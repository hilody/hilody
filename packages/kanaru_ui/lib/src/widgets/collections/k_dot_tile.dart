import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_press_surface.dart';
import '../k_skeleton_line.dart';

/// Tile of a plain list of named entries that each carry a colour (a genre of
/// an online source): a colour dot, then the name on one line, on a
/// `surfaceContainerHigh` rounded surface. Tap, hover, pressed and keyboard
/// focus come from the shared press surface.
///
/// [KDotTile.skeleton] is the same tile while the entries are not known.
class KDotTile extends StatelessWidget {
  const KDotTile({super.key, required this.label, this.color, this.onTap})
    : _skeleton = false;

  /// Placeholder of the same size: a grey dot and a grey name bar. Not
  /// interactive and not part of the semantics tree.
  const KDotTile.skeleton({super.key})
    : label = '',
      color = null,
      onTap = null,
      _skeleton = true;

  /// The name, one line, ellipsised.
  final String label;

  /// Dot colour as `0xRRGGBB` (alpha is ignored); null = the theme's
  /// `primary`.
  final int? color;

  /// Null = not tappable (no focus, no layers).
  final VoidCallback? onTap;

  final bool _skeleton;

  /// Least height; the tile grows past it when the text scale needs more.
  static const double minHeight = 56;

  static const double _dot = 12;
  static const double _gap = KSpace.x3;
  static const double _side = KSpace.x4;
  static const double _vertical = KSpace.x3;

  /// The label's font size and line height are fixed here (14 / 20, w600) so
  /// the drawn text and [extentOf] cannot drift apart.
  static const double _fontSize = 14;
  static const double _lineHeight = 20 / 14;

  /// Height of a tile under [scaler]: its one text line plus padding, never
  /// under [minHeight]. Give it to `KCollectionGrid.footerExtent`.
  static double extentOf(TextScaler scaler) {
    final line = (scaler.scale(_fontSize) * _lineHeight).ceilToDouble();
    return math.max(minHeight, line + 2 * _vertical);
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final fill = scheme.surfaceContainerHigh;
    if (_skeleton) {
      return ExcludeSemantics(
        child: _face(
          fill,
          scheme.surfaceContainerHighest,
          Expanded(
            child: KSkeletonLine(
              fontSize: _fontSize,
              widthFactor: 0.6,
              lineHeight: _lineHeight,
              color: scheme.surfaceContainerHighest,
            ),
          ),
        ),
      );
    }
    final dot = color == null ? scheme.primary : Color(0xFF000000 | color!);
    final style = Theme.of(context).textTheme.titleSmall?.copyWith(
      fontSize: _fontSize,
      height: _lineHeight,
      fontWeight: FontWeight.w600,
      color: scheme.onSurface,
    );
    return KPressSurface(
      onPressed: onTap,
      radius: KRadius.md,
      semanticLabel: label,
      builder: (context, overlay, _) => _face(
        Color.alphaBlend(scheme.onSurface.withValues(alpha: overlay), fill),
        dot,
        Expanded(
          child: Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: style,
          ),
        ),
      ),
    );
  }

  Widget _face(Color fill, Color dot, Widget name) {
    return DecoratedBox(
      decoration: ShapeDecoration(
        color: fill,
        shape: const RoundedRectangleBorder(borderRadius: KRadius.md),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: minHeight),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: _side,
            vertical: _vertical,
          ),
          child: Row(
            children: [
              DecoratedBox(
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                child: const SizedBox.square(dimension: _dot),
              ),
              const SizedBox(width: _gap),
              name,
            ],
          ),
        ),
      ),
    );
  }
}
