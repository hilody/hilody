import 'dart:math' as math;

import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'dock_geometry.dart';

/// The mobile shell's bottom dock: the selection panel, then the mini player
/// and the bottom bar, painted in that order (the bar last, so a mini player
/// card swiped down slides behind it).
///
/// The mini player and the bar are stacked below [KBreakpoints.compactSheet]
/// (measured after the left and right system insets) and share one row from
/// there: 72 high, the mini player left, the bar right at [dockBarMinWidth]
/// to [dockBarMaxWidth] (as wide as the mini player's text area allows). With
/// no song the bar is alone, centred and 56 high. Both layouts are one `Flex`
/// that only changes direction, so the blocks keep their state when the
/// window rotates.
///
/// The dock owns every distance: [dockGap] between two shown blocks, nothing
/// above the top one, the left and right system insets plus [dockSideMargin]
/// at the sides, and [dockBottomGap] under the last block. The blocks have no outer
/// margin. A null block is not shown and adds no gap. The gaps are not hit
/// targets: a touch there reaches the page below.
///
/// It goes in the Scaffold's `bottomNavigationBar` (with `extendBody`), which
/// pads the page and places SnackBars above it. While [hidden] (the keyboard
/// is open) it is kept but takes no room.
///
/// Its height is capped so that [topInset] + the page header + a two-line
/// SnackBar still fit above it. The selection panel gives way first (down to
/// its header); the other blocks and the gaps are never cut by the cap. In a
/// window too short even for them, the top of the dock is cut and the bottom
/// bar stays whole.
class MobileDock extends StatelessWidget {
  const MobileDock({
    super.key,
    this.selection,
    this.selectionShown = true,
    this.miniPlayer,
    this.bottomBar,
    this.hidden = false,
    this.topInset = 0,
    this.miniPlayerHeight = 0,
    this.miniPlayerChromeWidth = 0,
  });

  /// The selection slot. It stays mounted while empty (its Back listener
  /// lives there); [selectionShown] says whether it takes room and a gap.
  final Widget? selection;
  final bool selectionShown;
  final Widget? miniPlayer;
  final Widget? bottomBar;
  final bool hidden;

  /// The system inset above the page (status bar).
  final double topInset;

  /// Height of [miniPlayer] when shown.
  final double miniPlayerHeight;

  /// Width of [miniPlayer] without its text area; the one-row layout keeps
  /// [dockMiniTextMin] for the text after it.
  final double miniPlayerChromeWidth;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final platform = Theme.of(context).platform;
    final bottomGap = dockBottomGap(platform, media.padding.bottom);
    final hasMini = miniPlayer != null;
    final hasBar = bottomBar != null;
    final hasSelection = selection != null && selectionShown;
    // Height of the mini player / bar row (stacked: the two and their gap).
    double rowHeight(bool wide) => wide
        ? (hasMini ? miniPlayerHeight : KLayout.bottomBar)
        : (hasMini ? miniPlayerHeight : 0) +
              (hasBar ? KLayout.bottomBar : 0) +
              (hasMini && hasBar ? dockGap : 0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = dockIsWide(
          constraints.maxWidth,
          media.padding.left,
          media.padding.right,
        );
        final rowWidth =
            constraints.maxWidth -
            media.padding.left -
            media.padding.right -
            2 * dockSideMargin;
        // Fixed blocks, their gaps and the panel header: what the cap never
        // cuts.
        final fixed =
            bottomGap +
            rowHeight(wide) +
            (hasSelection
                ? KSelectionPanel.headerHeight +
                      (hasMini || hasBar ? dockGap : 0)
                : 0);
        final cap = math.min(
          constraints.maxHeight,
          math.max(constraints.maxHeight - topInset - dockRoomAbove, fixed),
        );
        final barWidth = !wide || !hasBar
            ? null
            : hasMini
            ? dockBarWidth(rowWidth, miniPlayerChromeWidth)
            : dockBarMaxWidth;
        return Offstage(
          offstage: hidden,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: cap),
            // Laid out at least [fixed] tall and bottom aligned, so a window
            // shorter than that cuts the top, not the bottom bar.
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
                      if (hasSelection && (hasMini || hasBar))
                        const SizedBox(height: dockGap),
                      if (hasMini || hasBar)
                        SizedBox(
                          key: const ValueKey('dock-row'),
                          height: wide ? rowHeight(true) : null,
                          child: _row(wide, barWidth),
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

  /// The mini player and the bar: a column, or a row when [wide]. Keyed, so a
  /// block keeps its state (the mini player's drag, its flight keys) when
  /// another one appears or goes, and when the direction changes.
  Widget _row(bool wide, double? barWidth) => Flex(
    direction: wide ? Axis.horizontal : Axis.vertical,
    mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (miniPlayer != null)
        // Fills what the bar leaves when wide; its own height otherwise.
        Flexible(
          key: const ValueKey('dock-mini'),
          flex: wide ? 1 : 0,
          fit: wide ? FlexFit.tight : FlexFit.loose,
          child: miniPlayer!,
        ),
      if (miniPlayer != null && bottomBar != null)
        const SizedBox.square(key: ValueKey('dock-gap'), dimension: dockGap),
      if (bottomBar != null)
        Flexible(
          key: const ValueKey('dock-bar'),
          flex: 0,
          child: SizedBox(width: barWidth, child: bottomBar),
        ),
    ],
  );
}
