import 'package:material_ui/material_ui.dart';

import '../../tokens/k_space.dart';

/// How far a plugin skin layer may bleed outside the seek band on a page with
/// standard 24 dp horizontal margins (Now Playing phone, lyrics screen phone,
/// desktop track column).
const double seekSkinBleedPage = KSpace.x6;

/// How far a plugin skin layer may bleed outside the seek band inside a card
/// or customise sheet with 12 dp horizontal padding.
const double seekSkinBleedCard = KSpace.x3;

/// Widens [child] horizontally by [bleed] on each side without changing this
/// widget's own layout width, so ancestor layers (`KPanelFade`,
/// `RepaintBoundary`, `Opacity`) and the seek bar itself get the full painted
/// box while surrounding layout stays anchored to the inner band.
///
/// With [bleed] == 0 this returns [child] untouched.
class KSeekBleedFrame extends StatelessWidget {
  const KSeekBleedFrame({super.key, required this.bleed, required this.child})
    : assert(bleed >= 0);

  final double bleed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (bleed <= 0) return child;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final widened = width.isFinite ? width + 2 * bleed : width;
        return OverflowBox(
          minWidth: widened,
          maxWidth: widened,
          minHeight: constraints.minHeight,
          maxHeight: constraints.maxHeight,
          child: child,
        );
      },
    );
  }
}
