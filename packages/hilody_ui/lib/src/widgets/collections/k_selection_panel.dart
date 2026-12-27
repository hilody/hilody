import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../layout/form_factor.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_shape.dart';
import '../../tokens/k_space.dart';
import '../k_floating_block.dart';

/// Frame of the floating multi-select panel: [header] (the controls row)
/// and, when [expanded], a [body] list below it. No state, no music types.
///
/// The corners are [KRadius.sm] everywhere, squarer than the mini player and
/// bottom bar so the panel reads as a tool, not as a second player.
/// Mobile: as wide as its parent (the dock or the sheet gives the margins),
/// elevation 3. [docked] (the mobile shell's dock): the shared
/// [KFloatingBlock] look. Desktop: 440 wide, centred, with a shadow. The body is a builder-based list from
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
    this.compact = false,
  });

  final Widget header;
  final Widget? body;
  final bool expanded;
  final double bodyHeight;
  final String? semanticLabel;

  /// The panel is a block of the mobile dock, beside the mini player and the
  /// bottom bar. Full width like any mobile panel.
  final bool docked;

  /// The thin line of a folded dock: round ends. Only with [docked].
  final bool compact;

  static const double desktopWidth = 440;
  static const double maxBodyHeight = 460;

  /// Height of the controls row the caller puts in [header].
  static const double headerHeight = 56;

  /// Height of the controls row when [compact].
  static const double compactHeight = 44;

  /// Under this width (a 320 dp phone) the controls row takes the whole panel:
  /// the caller's text needs the side padding more.
  static const double _paddedHeaderWidth = 320;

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
    return LayoutBuilder(
      builder: (context, constraints) {
        final room = constraints.hasBoundedHeight
            ? math.max(0.0, constraints.maxHeight - headerHeight)
            : double.infinity;
        final shownBody = math.min(bodyHeightFor(context, bodyHeight), room);
        final side = constraints.maxWidth < _paddedHeaderWidth
            ? 0.0
            : KSpace.x2;
        final column = Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.symmetric(horizontal: side),
              child: header,
            ),
            if (expanded && body != null)
              SizedBox(height: shownBody, child: body),
          ],
        );
        final duration = KMotion.duration(context, KMotion.normal);
        // An animated size with no time to run re-dirties itself in layout.
        final content = duration == Duration.zero
            ? column
            : AnimatedSize(
                duration: duration,
                alignment: Alignment.topCenter,
                child: column,
              );
        final panel = docked
            ? KFloatingBlock(
                borderRadius: compact ? KRadius.floating : KRadius.sm,
                clipBehavior: Clip.antiAlias,
                child: content,
              )
            : Material(
                elevation: mobile ? 3 : 8,
                shadowColor: scheme.shadow,
                color: scheme.surfaceContainerHigh,
                shape: const RoundedRectangleBorder(borderRadius: KRadius.sm),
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
