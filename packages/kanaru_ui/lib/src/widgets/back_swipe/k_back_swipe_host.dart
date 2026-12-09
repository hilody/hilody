import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

import '../../layout/k_page_bleed.dart';
import 'k_back_swipe_zone.dart';

/// Wraps the part of a shell that holds the page navigators, so every
/// sub-page ([KDetailPage]) can be left by dragging right from its left edge.
///
/// [canSwipe] is asked when a finger goes down, when the drag starts and when
/// it is released. Return false while Back does something other than leave the
/// page (the selection panel is expanded and Back collapses it, a settings page
/// opened from the chat returns to the chat).
///
/// Place it inside [KPageBleed], around the safe area. In landscape the page
/// box starts after the cutout, so a finger on the cutout strip never reaches
/// the page's own zone; the host lays a translucent listener over that strip
/// and asks what lies at the page's edge at the same height. Only if that is a
/// swipe zone does it hand the touch over, so a hidden tab, a covered page or
/// an open popover refuses it through the hit test itself. Without a bleed
/// (desktop shell) there is no strip and the host only carries [canSwipe].
class KBackSwipeHost extends StatefulWidget {
  const KBackSwipeHost({
    super.key,
    required this.canSwipe,
    required this.child,
  });

  final bool Function() canSwipe;
  final Widget child;

  @override
  State<KBackSwipeHost> createState() => _KBackSwipeHostState();
}

class _KBackSwipeHostState extends State<KBackSwipeHost> {
  final _childKey = GlobalKey();

  /// What the drags hold on to. It asks the widget that is current now, and
  /// says no once this host is gone (the app swapped its shells), so a drag
  /// that outlives the shell never calls a closure of a dead one.
  bool _ask() => mounted && widget.canSwipe();

  void _stripDown(PointerDownEvent event) {
    final box = _childKey.currentContext?.findRenderObject();
    if (box is! RenderBox || !box.hasSize) return;
    final edge = KPageBleed.of(context).left;
    final local = box.globalToLocal(event.position);
    final result = BoxHitTestResult();
    box.hitTest(result, position: Offset(edge + 1, local.dy));
    backSwipeTargetIn(result.path)?.offerPointer(event);
  }

  @override
  Widget build(BuildContext context) {
    final strip = KPageBleed.of(context).left;
    return KBackSwipeScope(
      canSwipe: _ask,
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          KeyedSubtree(key: _childKey, child: widget.child),
          if (strip > 0)
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: strip,
              child: Listener(
                behavior: HitTestBehavior.translucent,
                onPointerDown: _stripDown,
              ),
            ),
        ],
      ),
    );
  }
}
