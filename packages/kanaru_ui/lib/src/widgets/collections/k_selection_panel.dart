import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../k_floating_block.dart';

/// Frame of the floating multi-select panel: [header] (the controls row)
/// and, when [expanded], a [body] list below it. No state, no music types.
///
/// Mobile: as wide as its parent (the dock or the sheet gives the margins),
/// radius 20, elevation 3. [docked] (the mobile shell's dock): radius
/// [KRadius.floating] on the shared [KFloatingBlock] look. Desktop: 440 wide,
/// centred, radius 22, with a shadow. The body is a builder-based list from
/// the caller; the frame gives it [bodyHeight] (clamped to [maxBodyHeight])
/// so it scrolls inside the frame instead of laying out every row.
class KSelectionPanel extends StatelessWidget {
  const KSelectionPanel({
    super.key,
    required this.header,
    this.body,
    this.expanded = false,
    this.bodyHeight = maxBodyHeight,
    this.semanticLabel,
    this.docked = false,
  });

  final Widget header;
  final Widget? body;
  final bool expanded;
  final double bodyHeight;
  final String? semanticLabel;

  /// The panel is a block of the mobile dock, beside the mini player and the
  /// bottom bar. Full width like any mobile panel.
  final bool docked;

  static const double desktopWidth = 440;
  static const double maxBodyHeight = 460;

  /// Height of the controls row the caller puts in [header].
  static const double headerHeight = 56;

  /// Height the body gets: [bodyHeight] clamped to [maxBodyHeight] and to
  /// half the window, so the page stays reachable on a short one.
  static double bodyHeightFor(BuildContext context, double bodyHeight) =>
      math.min(
        math.min(bodyHeight, maxBodyHeight),
        MediaQuery.sizeOf(context).height * 0.5,
      );

  /// Height of the whole panel (the single source for the panel and for the
  /// room a page leaves for it).
  static double heightFor(
    BuildContext context, {
    required bool expanded,
    required double bodyHeight,
  }) => headerHeight + (expanded ? bodyHeightFor(context, bodyHeight) : 0);

  @override
  Widget build(BuildContext context) {
    final mobile = docked || FormFactor.of(context) == FormFactor.mobile;
    final scheme = Theme.of(context).colorScheme;
    final radius = mobile
        ? KRadius.lg
        : const BorderRadius.all(Radius.circular(22));
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.hasBoundedHeight
            ? math.max(0.0, constraints.maxHeight - headerHeight)
            : double.infinity;
        final shownBody = math.min(bodyHeightFor(context, bodyHeight), room);
        final content = AnimatedSize(
          duration: KMotion.normal,
          alignment: Alignment.topCenter,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              if (expanded && body != null)
                SizedBox(height: shownBody, child: body),
            ],
          ),
        );
        final panel = docked
            ? KFloatingBlock(
                borderRadius: KRadius.floating,
                clipBehavior: Clip.antiAlias,
                child: content,
              )
            : Material(
                elevation: mobile ? 3 : 8,
                shadowColor: scheme.shadow,
                color: scheme.surfaceContainerHigh,
                shape: RoundedRectangleBorder(borderRadius: radius),
                clipBehavior: Clip.antiAlias,
                child: content,
              );
        return Semantics(
          container: true,
          label: semanticLabel,
          child: mobile
              ? panel
              : Center(
                  heightFactor: 1,
                  child: SizedBox(width: desktopWidth, child: panel),
                ),
        );
      },
    );
  }
}
