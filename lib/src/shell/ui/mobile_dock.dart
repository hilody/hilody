import 'dart:math' as math;

import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'dock_geometry.dart';

/// The mobile shell's bottom dock: the selection panel, the mini player and
/// the bottom bar, top to bottom, painted in that order (the bar last, so a
/// mini player card swiped down slides behind it).
///
/// The dock owns every distance: [dockGap] between two shown blocks, nothing
/// above the top one, the left and right system insets plus [dockGap] at the
/// sides, and [dockBottomGap] under the last block. The blocks have no outer
/// margin. A null block is not shown and adds no gap. The gaps are not hit
/// targets: a touch there reaches the page below.
///
/// It goes in the Scaffold's `bottomNavigationBar` (with `extendBody`), which
/// pads the page and places SnackBars above it. While [hidden] (the keyboard
/// is open) it is kept but takes no room.
///
/// Its height is capped so that [topInset] + the page header + a two-line
/// SnackBar still fit above it. The selection panel gives way first (down to
/// its header); the other blocks and the gaps are never cut.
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

  /// Height of [miniPlayer] when shown; used only to size the cap.
  final double miniPlayerHeight;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final platform = Theme.of(context).platform;
    final bottomGap = dockBottomGap(platform, media.padding.bottom);
    // Keyed, so a block keeps its state (the mini player's drag, its flight
    // keys) when another one appears or goes and shifts its position.
    final blocks = <Widget>[
      if (miniPlayer != null)
        KeyedSubtree(key: const ValueKey('dock-mini'), child: miniPlayer!),
      if (bottomBar != null)
        KeyedSubtree(key: const ValueKey('dock-bar'), child: bottomBar!),
    ];
    // Fixed blocks, their gaps and the panel header: what the cap never cuts.
    final fixed =
        bottomGap +
        (miniPlayer != null ? miniPlayerHeight : 0) +
        (bottomBar != null ? KLayout.bottomBar : 0) +
        (blocks.length > 1 ? dockGap : 0) +
        (selection != null && selectionShown
            ? dockGap + KSelectionPanel.headerHeight
            : 0);
    return LayoutBuilder(
      builder: (context, constraints) {
        final cap = math.min(
          constraints.maxHeight,
          math.max(constraints.maxHeight - topInset - dockRoomAbove, fixed),
        );
        return Offstage(
          offstage: hidden,
          child: ConstrainedBox(
            constraints: BoxConstraints(maxHeight: cap),
            child: Padding(
              padding: EdgeInsets.fromLTRB(
                media.padding.left + dockGap,
                0,
                media.padding.right + dockGap,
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
                  if (selection != null && selectionShown && blocks.isNotEmpty)
                    const SizedBox(height: dockGap),
                  for (var i = 0; i < blocks.length; i++) ...[
                    if (i > 0) const SizedBox(height: dockGap),
                    blocks[i],
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
