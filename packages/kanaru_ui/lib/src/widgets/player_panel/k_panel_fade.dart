import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/widgets.dart';

import '../../tokens/k_panel_feel.dart';

/// Fades [child] according to [KPanelFeel.windowOpacity] driven by [progress],
/// without rebuilding or laying out [child] per frame. When [progress] is null,
/// renders [child] directly at full opacity.
class KPanelFade extends StatelessWidget {
  const KPanelFade({
    super.key,
    required this.progress,
    required this.fadeInStart,
    this.fadeOutEnd = KPanelFeel.queueFadeOutEnd,
    required this.child,
  });

  final ValueListenable<double>? progress;
  final double fadeInStart;
  final double fadeOutEnd;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final listenable = progress;
    if (listenable == null) return child;
    return AnimatedBuilder(
      animation: listenable,
      child: child,
      builder: (_, content) => Opacity(
        opacity: KPanelFeel.windowOpacity(
          listenable.value,
          fadeInStart: fadeInStart,
          fadeOutEnd: fadeOutEnd,
        ),
        child: content,
      ),
    );
  }
}
