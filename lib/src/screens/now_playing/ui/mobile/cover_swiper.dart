import 'package:flutter/gestures.dart'
    show DragStartBehavior, PointerDeviceKind;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'cover_swipe.dart';

export 'cover_swipe.dart';

/// Swipe the cover sideways to change track: left = next, right = previous.
/// The cover follows the finger and the neighbour's cover comes in one page
/// behind it. Past 25 % of the cover, or on a fast fling, the slide finishes
/// and then the track changes: the new cover stands where the neighbour stood.
/// Short of that, or when the change fails, it returns. With nowhere to go it
/// follows at 30 % and springs back (the buttons raise the "first/last track"
/// notice). With reduced motion the two covers cross fade in place. Vertical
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
    this.swipe,
    this.previousCover,
    this.nextCover,
    this.step,
    this.locked,
    required this.child,
  });

  /// True while the finger belongs elsewhere (the tonearm is held): a swipe
  /// then does nothing.
  final bool Function()? locked;

  /// How far apart the pages stand, as for the records: a neighbour is that
  /// far off and a drag past 25 % of this widget's width changes track. Null: a
  /// page is that width and 25 % of the cover does it.
  final double? step;

  /// The motion, when others follow it too; its owner reports a track change
  /// to it. Null makes one, told by [entryId].
  final CoverSwipe? swipe;

  /// The neighbours' covers, laid out like [child]; kept built at rest so
  /// their pictures are ready.
  final Widget? previousCover;
  final Widget? nextCover;

  /// The current queue entry; a change puts the cover at rest.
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
  CoverSwipe? _own;
  CoverSwipe get _swipe => widget.swipe ?? (_own ??= CoverSwipe(vsync: this));

  /// The system took the finger (the Back gesture): the release that follows
  /// is not one.
  bool _taken = false;

  /// The drag under the finger is not the cover's: it began while locked, or
  /// in the system gesture area.
  bool _lockedDrag = false;

  bool get _isLocked => widget.locked?.call() ?? false;

  @override
  void dispose() {
    _own?.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(CoverSwiper oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.entryId != widget.entryId) _own?.entryChanged();
  }

  /// A touch at a screen edge is the system's Back gesture.
  bool _atSystemEdge(DragStartDetails d) {
    if (d.kind != PointerDeviceKind.touch) return false;
    final inset = MediaQuery.systemGestureInsetsOf(context);
    final view = View.of(context);
    final width = view.physicalSize.width / view.devicePixelRatio;
    final x = d.globalPosition.dx;
    return x < inset.left || x > width - inset.right;
  }

  void _start(DragStartDetails d) {
    _lockedDrag = _isLocked || _atSystemEdge(d);
    if (_lockedDrag) return;
    final width = context.size?.width ?? 1;
    if (widget.step case final step?) {
      _swipe.start(side: width, step: step);
      return;
    }
    final side =
        context.getInheritedWidgetOfExactType<NowPlayingBleed>() == null
        ? NowPlayingCoverBox.sideWithin(width, widget.heightBudget)
        : width;
    _swipe.start(side: side, step: width);
  }

  void _end(DragEndDetails d) {
    if (_lockedDrag) return;
    if (_taken || _isLocked) {
      _swipe.cancel(context);
      return;
    }
    _swipe.end(
      context,
      velocity: d.velocity.pixelsPerSecond.dx,
      hasPrevious: widget.hasPrevious,
      hasNext: widget.hasNext,
      // Taken now: the skip may be sent after this state is gone.
      onPrevious: widget.onPrevious,
      onNext: widget.onNext,
    );
  }

  /// [cover] at [place] pages from the current one (-1 previous, 0, 1 next).
  Widget _page(int place, Widget cover, {required bool still}) {
    final page = ListenableBuilder(
      listenable: _swipe,
      builder: (context, child) {
        final d = _swipe.distance;
        final coming = d < 0 ? 1 : -1;
        final faded = d < 0 ? widget.nextCover : widget.previousCover;
        final opacity = !still || faded == null
            ? 1.0
            : place == 0
            ? 1 - d.abs()
            : d.abs();
        return Offstage(
          offstage: place != 0 && (d == 0 || place != coming),
          child: Transform.translate(
            offset: Offset(
              still ? 0 : _swipe.offset + place * (widget.step ?? 0),
              0,
            ),
            child: FractionalTranslation(
              translation: Offset(
                still || widget.step != null ? 0 : place.toDouble(),
                0,
              ),
              child: Opacity(opacity: opacity, child: child),
            ),
          ),
        );
      },
      child: cover,
    );
    return place == 0
        ? page
        : Positioned.fill(
            child: IgnorePointer(child: ExcludeSemantics(child: page)),
          );
  }

  @override
  Widget build(BuildContext context) {
    final still = MediaQuery.disableAnimationsOf(context);
    return Listener(
      onPointerDown: (_) {
        _taken = false;
        _swipe.flush();
      },
      onPointerCancel: (_) => _taken = true,
      child: GestureDetector(
        behavior: HitTestBehavior.translucent,
        dragStartBehavior: DragStartBehavior.down,
        onHorizontalDragStart: _start,
        onHorizontalDragUpdate: (d) {
          if (_lockedDrag || _isLocked) return;
          _swipe.update(
            d.delta.dx,
            hasPrevious: widget.hasPrevious,
            hasNext: widget.hasNext,
          );
        },
        onHorizontalDragEnd: _end,
        child: Stack(
          children: [
            _page(0, widget.child, still: still),
            if (widget.previousCover case final cover?)
              _page(-1, cover, still: still),
            if (widget.nextCover case final cover?)
              _page(1, cover, still: still),
          ],
        ),
      ),
    );
  }
}
