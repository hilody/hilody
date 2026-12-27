import 'dart:math' as math;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'dock_geometry.dart';

/// The mobile shell's bottom dock: the selection panel, the strip of the
/// minimised web page, the mini player and the bottom bar, top to bottom,
/// painted in that order (the bar last, so a mini player card swiped down
/// slides behind it).
///
/// The dock shows the blocks it is given and no others: the shell passes no
/// bar from [KBreakpoints.compactSheet] wide (see [dockHasBar]), where the
/// mini player takes the whole row.
///
/// The dock owns every distance: [dockGap] between two shown blocks, nothing
/// above the top one, the left and right system insets plus [dockSideMargin]
/// at the sides, and [dockBottomGap] under the last block. The blocks have no
/// outer margin. A null block is not shown and adds no gap. The gaps are not
/// hit targets: a touch there reaches the page below.
///
/// It goes in the Scaffold's `bottomNavigationBar` (with `extendBody`), which
/// pads the page and places SnackBars above it. While [hidden] (the keyboard
/// is open) it is kept but takes no room.
///
/// Its height is capped so that [topInset] + the page header + a two-line
/// SnackBar still fit above it. The selection panel gives way first (down to
/// its header); the other blocks and the gaps are never cut by the cap. In a
/// window too short even for them, the top of the dock is cut and the bottom
/// block stays whole.
class MobileDock extends StatelessWidget {
  const MobileDock({
    super.key,
    this.selection,
    this.selectionShown = true,
    this.strip,
    this.miniPlayer,
    this.bottomBar,
    this.hidden = false,
    this.topInset = 0,
    this.miniPlayerHeight = 0,
  });

  /// The selection slot. It stays mounted while empty (its Back listener
  /// lives there); [selectionShown] says whether it takes room and a gap.
  final Widget? selection;
  final bool selectionShown;

  /// The minimised web page, [dockStripHeight] tall.
  final Widget? strip;
  final Widget? miniPlayer;
  final Widget? bottomBar;
  final bool hidden;

  /// The system inset above the page (status bar).
  final double topInset;

  /// Height of [miniPlayer] when shown.
  final double miniPlayerHeight;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final platform = Theme.of(context).platform;
    final bottomGap = dockBottomGap(platform, media.padding.bottom);
    final hasMini = miniPlayer != null;
    final hasBar = bottomBar != null;
    final hasStrip = strip != null;
    final hasSelection = selection != null && selectionShown;
    final hasBlock = hasStrip || hasMini || hasBar;
    final rowHeight =
        (hasStrip ? dockStripHeight : 0) +
        (hasMini ? miniPlayerHeight : 0) +
        (hasBar ? KLayout.bottomBar : 0) +
        (hasStrip && (hasMini || hasBar) ? dockGap : 0) +
        (hasMini && hasBar ? dockGap : 0);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Fixed blocks, their gaps and the panel header: what the cap never
        // cuts.
        final fixed =
            bottomGap +
            rowHeight +
            (hasSelection
                ? KSelectionPanel.headerHeight + (hasBlock ? dockGap : 0)
                : 0);
        final cap = math.min(
          constraints.maxHeight,
          math.max(constraints.maxHeight - topInset - dockRoomAbove, fixed),
        );
        return Offstage(
          offstage: hidden,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: cap),
            // Laid out at least [fixed] tall and bottom aligned, so a window
            // shorter than that cuts the top, not the bottom block.
            child: UnconstrainedBox(
              constrainedAxis: Axis.horizontal,
              alignment: Alignment.bottomCenter,
              clipBehavior: Clip.hardEdge,
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: math.max(cap, fixed)),
                child: Padding(
                  padding: EdgeInsets.fromLTRB(
                    media.padding.left + dockSideMargin,
                    0,
                    media.padding.right + dockSideMargin,
                    bottomGap,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (selection != null)
                        Flexible(
                          key: const ValueKey('dock-selection'),
                          child: selection!,
                        ),
                      if (hasSelection && hasBlock)
                        const SizedBox(height: dockGap),
                      if (hasStrip)
                        SizedBox(
                          key: const ValueKey('dock-strip'),
                          height: dockStripHeight,
                          child: strip,
                        ),
                      if (hasStrip && (hasMini || hasBar))
                        const SizedBox(height: dockGap),
                      if (hasMini)
                        SizedBox(
                          key: const ValueKey('dock-mini'),
                          height: miniPlayerHeight,
                          child: miniPlayer,
                        ),
                      if (hasMini && hasBar)
                        const SizedBox(
                          key: ValueKey('dock-gap'),
                          height: dockGap,
                        ),
                      if (hasBar)
                        KeyedSubtree(
                          key: const ValueKey('dock-bar'),
                          child: bottomBar!,
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
