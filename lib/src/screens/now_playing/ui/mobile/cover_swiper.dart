import 'package:flutter/gestures.dart' show DragStartBehavior;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'cover_swipe.dart';

export 'cover_swipe.dart';

/// Swipe the cover sideways to change track: left = next, right = previous.
/// The cover follows the finger; past 25 % of its width, or on a fast fling,
/// it slides out and the new one slides in when [entryId] changes. Short of
/// that it springs back. At the first or last entry it moves at most 30 % and
/// springs back (the buttons raise the "first/last track" notice). Vertical
/// drags are not taken: the page scrolls.
class CoverSwiper extends StatefulWidget {
  const CoverSwiper({
    super.key,
    required this.entryId,
    required this.hasPrevious,
    required this.hasNext,
    required this.onPrevious,
    required this.onNext,
    this.heightBudget,
    required this.child,
  });

  /// The current queue entry; a change after a swipe brings the new cover in.
  final int? entryId;
  final bool hasPrevious;
  final bool hasNext;
  final VoidCallback onPrevious;
  final VoidCallback onNext;

  /// Height the cover box was given ([NowPlayingCoverBox.heightBudget]), so a
  /// swipe is measured by the cover that is drawn.
  final double? heightBudget;

  /// The cover box. Its width decides how far a swipe has to go.
  final Widget child;

  @override
  State<CoverSwiper> createState() => _CoverSwiperState();
}

class _CoverSwiperState extends State<CoverSwiper>
    with SingleTickerProviderStateMixin {
  late final _swipe = CoverSwipe(vsync: this);

  @override
  void dispose() {
    _swipe.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(CoverSwiper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entryId != widget.entryId) _swipe.entryChanged(context);
  }

  void _start(DragStartDetails _) {
    final width = context.size?.width ?? 1;
    final side = NowPlayingCoverBox.sideWithin(width, widget.heightBudget);
    _swipe.start(side: side, step: side + KSpace.x6);
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragStart: _start,
      onHorizontalDragUpdate: (d) => _swipe.update(
        d.delta.dx,
        hasPrevious: widget.hasPrevious,
        hasNext: widget.hasNext,
      ),
      onHorizontalDragEnd: (d) => _swipe.end(
        this.context,
        velocity: d.velocity.pixelsPerSecond.dx,
        hasPrevious: widget.hasPrevious,
        hasNext: widget.hasNext,
        onPrevious: widget.onPrevious,
        onNext: widget.onNext,
      ),
      child: ListenableBuilder(
        listenable: _swipe,
        builder: (context, child) =>
            Transform.translate(offset: Offset(_swipe.offset, 0), child: child),
        child: widget.child,
      ),
    );
  }
}
