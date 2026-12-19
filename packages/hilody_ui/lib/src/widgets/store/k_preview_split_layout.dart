import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_shape.dart';
import '../k_cover.dart';

/// Adaptive stage + info panel layout used by skin preview (Xem thử):
/// - mobile: [stage] on top, [panel] below capped at [mobilePanelMaxFraction]
///   of the viewport height;
/// - desktop: bordered [stage] on the left, [panel] of [desktopPanelWidth] on
///   the right.
class KPreviewSplitLayout extends StatelessWidget {
  const KPreviewSplitLayout({
    super.key,
    required this.stage,
    required this.panel,
    this.desktopPanelWidth = 340,
    this.mobilePanelMaxFraction = 0.6,
  });

  final Widget stage;
  final Widget panel;
  final double desktopPanelWidth;
  final double mobilePanelMaxFraction;

  @override
  Widget build(BuildContext context) {
    if (FormFactor.of(context) == FormFactor.desktop) {
      final scheme = Theme.of(context).colorScheme;
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(
                KLayout.gutterDesktop,
                0,
                0,
                KLayout.gutterDesktop,
              ),
              child: DecoratedBox(
                position: DecorationPosition.foreground,
                decoration: ShapeDecoration(
                  shape: RoundedRectangleBorder(
                    borderRadius: KRadius.lg,
                    side: BorderSide(color: scheme.outlineVariant),
                  ),
                ),
                child: ClipRRect(borderRadius: KRadius.lg, child: stage),
              ),
            ),
          ),
          SizedBox(width: desktopPanelWidth, child: panel),
        ],
      );
    }
    final maxPanelHeight =
        MediaQuery.sizeOf(context).height * mobilePanelMaxFraction;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: stage),
        ConstrainedBox(
          constraints: BoxConstraints(maxHeight: maxPanelHeight),
          child: panel,
        ),
      ],
    );
  }
}

/// Square [KCover] placeholder that shrinks smoothly to fit tight vertical or
/// horizontal room (capped at [maxSide]), collapsing cleanly when less than
/// 24 dp remains.
class KShrinkingCover extends StatelessWidget {
  const KShrinkingCover({
    super.key,
    required this.placeholderSeed,
    required this.maxSide,
    this.radius,
  });

  final String placeholderSeed;
  final double maxSide;
  final BorderRadius? radius;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final availH = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : maxSide;
        final availW = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : maxSide;
        final side = math
            .min(maxSide, math.min(availH, availW))
            .clamp(0.0, maxSide);
        if (side < 24) return const SizedBox.shrink();
        return Center(
          child: ExcludeSemantics(
            child: KCover(
              image: null,
              size: side,
              placeholderSeed: placeholderSeed,
              radius: radius,
            ),
          ),
        );
      },
    );
  }
}
