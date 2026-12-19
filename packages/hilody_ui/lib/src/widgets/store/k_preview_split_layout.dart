import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_layout.dart';
import '../../tokens/k_shape.dart';
import '../k_cover.dart';

/// Adaptive stage + info panel layout used by skin preview (Xem thử):
/// - desktop, or non-desktop viewports at least [KBreakpoints.compactSheet]
///   wide whose available height would leave [stage] below [minStageHeight]
///   when stacked (e.g. a phone in landscape): bordered [stage] on the left,
///   scrollable [panel] on the right (capped at [desktopPanelWidth] and
///   [compactSplitPanelMaxFraction] of available width on compact splits);
/// - stacked mobile: [stage] on top (at least [minStageHeight] when room
///   exists), [panel] below capped at [mobilePanelMaxFraction] of the
///   available height.
class KPreviewSplitLayout extends StatelessWidget {
  const KPreviewSplitLayout({
    super.key,
    required this.stage,
    required this.panel,
    this.desktopPanelWidth = defaultDesktopPanelWidth,
    this.mobilePanelMaxFraction = defaultMobilePanelMaxFraction,
    this.minStageHeight = defaultMinStageHeight,
  });

  /// Default right-panel width on desktop side-by-side layouts.
  static const double defaultDesktopPanelWidth = 340;

  /// Default cap on stacked mobile panel height as a fraction of layout height.
  static const double defaultMobilePanelMaxFraction = 0.6;

  /// Minimum stage height before switching wide short viewports (e.g. phone
  /// landscape) to side-by-side split: fits title, artist, seek bar band,
  /// timestamps, and playback controls with the shrinking cover collapsed.
  static const double defaultMinStageHeight = 260;

  /// Maximum width share of the right panel in non-desktop side-by-side split
  /// so the preview stage keeps at least 55 % of horizontal space.
  static const double compactSplitPanelMaxFraction = 0.45;

  final Widget stage;
  final Widget panel;
  final double desktopPanelWidth;
  final double mobilePanelMaxFraction;
  final double minStageHeight;

  /// Whether the enclosing [KPreviewSplitLayout] is currently laying out
  /// [stage] and [panel] side by side. Falls back to [FormFactor.desktop] when
  /// no [KPreviewSplitLayout] ancestor exists.
  static bool isSideBySideOf(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_KPreviewSplitScope>();
    if (scope != null) return scope.sideBySide;
    return FormFactor.of(context) == FormFactor.desktop;
  }

  @override
  Widget build(BuildContext context) {
    final desktop = FormFactor.of(context) == FormFactor.desktop;
    final media = MediaQuery.sizeOf(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final availW = constraints.hasBoundedWidth
            ? constraints.maxWidth
            : media.width;
        final availH = constraints.hasBoundedHeight
            ? constraints.maxHeight
            : media.height;
        final stackedStageFloor = availH * (1 - mobilePanelMaxFraction);
        final sideBySide =
            desktop ||
            (availW >= KBreakpoints.compactSheet &&
                stackedStageFloor < minStageHeight);

        if (sideBySide) {
          final scheme = Theme.of(context).colorScheme;
          final gutter = desktop ? KLayout.gutterDesktop : KLayout.gutterMobile;
          final panelWidth = desktop
              ? desktopPanelWidth
              : math.min(
                  desktopPanelWidth,
                  availW * compactSplitPanelMaxFraction,
                );
          return _KPreviewSplitScope(
            sideBySide: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: Padding(
                    padding: EdgeInsetsDirectional.fromSTEB(
                      gutter,
                      0,
                      0,
                      gutter,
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
                SizedBox(width: panelWidth, child: panel),
              ],
            ),
          );
        }

        final maxPanelHeight = math.max(
          0.0,
          math.min(availH * mobilePanelMaxFraction, availH - minStageHeight),
        );
        return _KPreviewSplitScope(
          sideBySide: false,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: ClipRect(child: stage)),
              ConstrainedBox(
                constraints: BoxConstraints(maxHeight: maxPanelHeight),
                child: panel,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _KPreviewSplitScope extends InheritedWidget {
  const _KPreviewSplitScope({required this.sideBySide, required super.child});

  final bool sideBySide;

  @override
  bool updateShouldNotify(_KPreviewSplitScope oldWidget) =>
      sideBySide != oldWidget.sideBySide;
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
