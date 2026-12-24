import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../tokens/k_space.dart';

/// Which edge of an anchored panel lines up with its anchor.
enum KAnchorAlign {
  /// Left edges aligned (the default of every anchored panel).
  start,

  /// Right edges aligned: panels opened from a Settings or first-run row.
  end,
}

/// The side of its anchor a panel opened on. One per opening: the delegate is
/// rebuilt while the panel is open, so it cannot remember this itself.
class AnchoredPanelSide {
  bool? above;
}

/// Places a panel under [anchor] ([align]: left or right edges aligned),
/// clamped to the screen and flipped above the anchor when there is no room
/// below (or, with [stayBelow], kept under it and shortened). With no room on
/// either side it stays under the anchor and moves up only as far as needed.
/// Used by the desktop popovers and panels that open from a row or an icon.
class AnchoredPanelLayout extends SingleChildLayoutDelegate {
  AnchoredPanelLayout(
    this.anchor, {
    this.align = KAnchorAlign.start,
    this.system = EdgeInsets.zero,
    this.stayBelow = false,
    this.side,
  });

  final Rect anchor;
  final KAnchorAlign align;

  /// The system bars: the panel keeps clear of them, over the usual margin.
  final EdgeInsets system;

  /// The panel always sits under the anchor and gets only the room below it
  /// (its content scrolls), instead of moving up over the anchor when it is
  /// too tall. For a panel opened by a button that must stay visible and
  /// clickable.
  final bool stayBelow;

  /// Keeps the side chosen at the first layout while the panel changes height;
  /// null chooses it again on every layout.
  final AnchoredPanelSide? side;

  /// Least height a [stayBelow] panel keeps when the anchor is almost at the
  /// bottom of the window, so the constraints stay valid.
  static const double minStayBelowHeight = 48;

  /// Global rect of the box behind [key], or null when it is not on screen.
  static Rect? rectOf(GlobalKey? key) {
    final box = key?.currentContext?.findRenderObject();
    return box is RenderBox && box.attached
        ? box.localToGlobal(Offset.zero) & box.size
        : null;
  }

  double get _top => math.max(KSpace.x4, system.top + KSpace.x1);
  double get _left => math.max(KSpace.x4, system.left + KSpace.x1);
  double get _right => math.max(KSpace.x4, system.right + KSpace.x1);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints constraints) {
    final maxWidth = math.max(0.0, constraints.maxWidth - _left - _right);
    if (!stayBelow) {
      return BoxConstraints(
        maxWidth: maxWidth,
        maxHeight: math.max(
          0.0,
          constraints.maxHeight - _top - KSpace.x4 - system.bottom,
        ),
      );
    }
    final room =
        constraints.maxHeight - KSpace.x4 - system.bottom - _belowAnchor;
    return BoxConstraints(
      maxWidth: maxWidth,
      maxHeight: math.max(room, minStayBelowHeight),
    );
  }

  double get _belowAnchor => anchor.bottom + KSpace.x1;

  @override
  Offset getPositionForChild(Size size, Size childSize) {
    final wanted = switch (align) {
      KAnchorAlign.start => anchor.left,
      KAnchorAlign.end => anchor.right - childSize.width,
    };
    final x = wanted.clamp(
      _left,
      (size.width - childSize.width - _right).clamp(_left, size.width),
    );
    final limit = size.height - KSpace.x4 - system.bottom;
    final below = _belowAnchor;
    if (stayBelow) return Offset(x, below);
    final top = anchor.top - KSpace.x1 - childSize.height;
    final above =
        side?.above ?? (below + childSize.height > limit && top >= _top);
    side?.above = above;
    final y = (above ? top : math.min(below, limit - childSize.height)).clamp(
      _top,
      size.height,
    );
    return Offset(x, y);
  }

  @override
  bool shouldRelayout(AnchoredPanelLayout oldDelegate) =>
      anchor != oldDelegate.anchor ||
      align != oldDelegate.align ||
      system != oldDelegate.system ||
      stayBelow != oldDelegate.stayBelow;
}
