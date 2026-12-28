import 'dart:math' as math;

import 'package:flutter/rendering.dart';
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
/// The [minimised] button is at the end of the lowest row: beside the bar
/// under [KBreakpoints.compactSheet] (in a row of the bar's height when there
/// is no bar), beside the mini player from there.
///
/// The dock owns every distance: [dockGap] between two shown blocks, nothing
/// above the top one, the left and right system insets plus [dockSideMargin]
/// at the sides, and [dockBottomGap] under the last block. The blocks have no
/// outer margin. A null block is not shown and adds no gap. The gaps are not
/// hit targets: a touch there reaches the page below.
///
/// Under a [KDockFold] it folds: the strip and the bar slide down and fade, the
/// mini player drops to the bar's place and the selection follows. Only
/// transforms, so the dock keeps its height and the page its padding; the room
/// the blocks leave lets touches through.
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
    this.arrival = kAlwaysCompleteAnimation,
    this.stripStays = false,
    this.minimised,
    this.minimisedStays = false,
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

  /// 0 to 1 while the dock comes back: every block rises into its place and
  /// fades in, but a strip that [stripStays] and a button that
  /// [minimisedStays].
  final Animation<double> arrival;
  final bool stripStays;

  /// The button of what is minimised, [dockButton] square.
  final Widget? minimised;
  final bool minimisedStays;

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    final platform = Theme.of(context).platform;
    final bottomGap = dockBottomGap(platform, media.padding.bottom);
    final hasMini = miniPlayer != null;
    final hasBar = bottomBar != null;
    final hasStrip = strip != null;
    final hasSelection = selection != null && selectionShown;
    final hasButton = minimised != null;
    final inBarRow =
        hasButton &&
        (hasBar ||
            dockHasBar(
              media.size.width,
              media.padding.left,
              media.padding.right,
            ));
    final inMiniRow = hasButton && !inBarRow;
    final hasMiniRow = hasMini || inMiniRow;
    final hasBarRow = hasBar || inBarRow;
    final hasBlock = hasStrip || hasMiniRow || hasBarRow;
    final fold = KDockFold.maybeOf(context);
    final miniDrop = hasBar ? KLayout.bottomBar + dockGap : 0.0;
    final rowHeight =
        (hasStrip ? dockStripHeight : 0) +
        (hasMini
            ? miniPlayerHeight
            : inMiniRow
            ? dockButton
            : 0) +
        (hasBarRow ? KLayout.bottomBar : 0) +
        (hasStrip && (hasMiniRow || hasBarRow) ? dockGap : 0) +
        (hasMiniRow && hasBarRow ? dockGap : 0);
    // Half of the way from the top of what arrives to the screen edge.
    final rise =
        (rowHeight +
            bottomGap -
            (hasStrip && stripStays ? dockStripHeight + dockGap : 0)) /
        2;
    // The rise goes outside every fold transform and the fade inside: a box
    // between two transforms would miss the taps on what they moved.
    Widget rising(Widget child, {bool stays = false}) => _Rising(
      arrival: stays ? kAlwaysCompleteAnimation : arrival,
      rise: rise,
      child: child,
    );
    Widget fading(Widget child, {bool stays = false}) => FadeTransition(
      opacity: stays ? kAlwaysCompleteAnimation : arrival,
      child: child,
    );
    // One block of a row and, at its end, the button. A row always, so that
    // the block keeps its state when the button comes or goes.
    Widget row(
      Widget? block, {
      required bool button,
      CrossAxisAlignment align = CrossAxisAlignment.center,
    }) {
      Widget? end;
      if (button) {
        end = SizedBox(
          width: dockButton,
          height: inBarRow ? KLayout.bottomBar : dockButton,
          child: Center(
            child: SizedBox.square(
              dimension: dockButton,
              child: fading(minimised!, stays: minimisedStays),
            ),
          ),
        );
        if (inBarRow) {
          end = _Folding(
            fold: fold,
            drop: KLayout.bottomBar + bottomGap,
            leaves: true,
            child: end,
          );
        }
        end = rising(end, stays: minimisedStays);
      }
      return _DockRow(
        crossAxisAlignment: align,
        children: [
          Expanded(child: block ?? const SizedBox.shrink()),
          if (end != null) ...[const SizedBox(width: dockGap), end],
        ],
      );
    }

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
                          child: rising(KDockFollow(child: fading(selection!))),
                        ),
                      if (hasSelection && hasBlock)
                        const SizedBox(height: dockGap),
                      if (hasStrip)
                        KeyedSubtree(
                          key: const ValueKey('dock-strip'),
                          child: rising(
                            _Folding(
                              fold: fold,
                              drop: miniDrop + KSpace.x6,
                              leaves: true,
                              child: SizedBox(
                                height: dockStripHeight,
                                child: fading(strip!, stays: stripStays),
                              ),
                            ),
                            stays: stripStays,
                          ),
                        ),
                      if (hasStrip && (hasMiniRow || hasBarRow))
                        const SizedBox(height: dockGap),
                      if (hasMiniRow)
                        KeyedSubtree(
                          key: const ValueKey('dock-mini'),
                          child: row(
                            hasMini
                                ? rising(
                                    _Folding(
                                      fold: fold,
                                      drop: miniDrop,
                                      child: SizedBox(
                                        height: miniPlayerHeight,
                                        child: fading(miniPlayer!),
                                      ),
                                    ),
                                  )
                                : null,
                            button: inMiniRow,
                            align: CrossAxisAlignment.end,
                          ),
                        ),
                      if (hasMiniRow && hasBarRow)
                        const SizedBox(
                          key: ValueKey('dock-gap'),
                          height: dockGap,
                        ),
                      if (hasBarRow)
                        KeyedSubtree(
                          key: const ValueKey('dock-bar'),
                          child: row(
                            hasBar
                                ? rising(
                                    _Folding(
                                      fold: fold,
                                      drop: KLayout.bottomBar + bottomGap,
                                      leaves: true,
                                      child: fading(bottomBar!),
                                    ),
                                  )
                                : null,
                            button: inBarRow,
                          ),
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

/// A row of the dock. Its blocks take touches where their transforms put
/// them, also outside the row's own box (a mini player folded down onto the
/// bar, a block on its way up).
class _DockRow extends Row {
  const _DockRow({super.crossAxisAlignment, required super.children});

  @override
  RenderFlex createRenderObject(BuildContext context) => _RenderDockRow(
    crossAxisAlignment: crossAxisAlignment,
    textDirection: getEffectiveTextDirection(context),
  );
}

class _RenderDockRow extends RenderFlex {
  _RenderDockRow({super.crossAxisAlignment, super.textDirection});

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) =>
      hitTestChildren(result, position: position);
}

/// A block of a returning dock: [rise] below its place at 0.
class _Rising extends StatelessWidget {
  const _Rising({
    required this.arrival,
    required this.rise,
    required this.child,
  });

  final Animation<double> arrival;
  final double rise;
  final Widget child;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: arrival,
    child: child,
    builder: (context, child) => Transform.translate(
      offset: Offset(0, (1 - arrival.value) * rise),
      child: child,
    ),
  );
}

/// A block of a folding dock, moved [drop] down when folded. One that [leaves]
/// also fades out and takes no touch, focus or screen reader.
class _Folding extends StatelessWidget {
  const _Folding({
    required this.fold,
    required this.drop,
    this.leaves = false,
    required this.child,
  });

  final KDockFold? fold;
  final double drop;
  final bool leaves;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final fold = this.fold;
    if (fold == null) return child;
    final moving = ValueListenableBuilder(
      valueListenable: fold.progress,
      child: child,
      builder: (context, t, child) => Transform.translate(
        offset: Offset(0, t * drop),
        child: leaves ? Opacity(opacity: 1 - t, child: child) : child,
      ),
    );
    if (!leaves) return moving;
    // Gone at opacity 0 for a screen reader too, and nothing folds with one.
    return IgnorePointer(
      ignoring: fold.folded,
      child: ExcludeFocus(excluding: fold.folded, child: moving),
    );
  }
}
