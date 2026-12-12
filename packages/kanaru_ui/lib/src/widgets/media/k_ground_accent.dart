import 'package:material_ui/material_ui.dart';

import 'colour_contrast.dart';
import 'page_ground.dart';

/// Smallest WCAG contrast the accent keeps on the ground.
const _minContrast = 4.5;

/// Gives [builder] the colour for accented text on the page ground above: the
/// theme's `primary`, or `onSurface` when `primary` is under 4.5 : 1 on the
/// base or on any stop painted over it.
///
/// The ground tweens its colours for 300 ms; this widget listens to them but
/// rebuilds only when the answer flips. With no ground above (or one that
/// draws nothing yet) the surface is the only colour checked.
class KGroundAccent extends StatefulWidget {
  const KGroundAccent({super.key, required this.builder});

  final Widget Function(BuildContext context, Color accent) builder;

  @override
  State<KGroundAccent> createState() => _KGroundAccentState();
}

class _KGroundAccentState extends State<KGroundAccent> {
  KPageGroundPaint? _paint;
  bool _plain = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final paint = KPageGround.maybeOf(context);
    if (paint != _paint) {
      _paint?.removeListener(_onPaint);
      _paint = paint;
      paint?.addListener(_onPaint);
    }
    _plain = _isPlain();
  }

  @override
  void dispose() {
    _paint?.removeListener(_onPaint);
    super.dispose();
  }

  void _onPaint() {
    final plain = _isPlain();
    if (plain != _plain) setState(() => _plain = plain);
  }

  /// True when `primary` fails somewhere on the ground.
  bool _isPlain() {
    final scheme = Theme.of(context).colorScheme;
    final primary = scheme.primary;
    final paint = _paint;
    if (paint == null) {
      return contrastRatio(primary, scheme.surface) < _minContrast;
    }
    final base = paint.base.withValues(alpha: 1);
    if (contrastRatio(primary, base) < _minContrast) return true;
    if (!paint.drawn) return false;
    for (final stop in paint.stops) {
      final painted = Color.alphaBlend(
        stop.withValues(alpha: stop.a * paint.strength),
        base,
      );
      if (contrastRatio(primary, painted) < _minContrast) return true;
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return widget.builder(context, _plain ? scheme.onSurface : scheme.primary);
  }
}
