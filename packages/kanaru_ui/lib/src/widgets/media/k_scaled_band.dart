import 'package:material_ui/material_ui.dart';

import 'waveform_bars.dart';

/// A whole seek band shown at [scale] of its size: [child] is laid out at the
/// full seek band height and `width / scale`, then scaled down to the width on
/// offer, so a small picture (a style card) is the same picture as on Now
/// Playing. Its height is `seekBandHeight * scale`.
class KScaledBand extends StatelessWidget {
  const KScaledBand({super.key, required this.scale, required this.child})
    : assert(scale > 0 && scale <= 1, 'scale must be in (0, 1]');

  final double scale;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) => !box.hasBoundedWidth
        // No width to scale to: draw the band at its own size.
        ? SizedBox(height: seekBandHeight, child: child)
        : SizedBox(
            height: seekBandHeight * scale,
            child: FittedBox(
              fit: BoxFit.fitWidth,
              child: SizedBox(
                width: box.maxWidth / scale,
                height: seekBandHeight,
                child: child,
              ),
            ),
          ),
  );
}
