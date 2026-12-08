import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../layout/k_page_bleed.dart';
import 'k_back_swipe_drag.dart';

/// Width of the strip at the page's left edge where a drag leaves the page.
const double kBackSwipeZoneWidth = 48;

/// How many page widths a sub-page's slide starts from. One whole screen, not
/// one page: the ground also covers the strips beside the page (cutouts in
/// landscape) and would otherwise start, and end, partly in view.
double kPageSlideFrom(BuildContext context) {
  final sides = KPageBleed.of(context).horizontal;
  final screen = MediaQuery.sizeOf(context).width;
  return sides > 0 && screen > sides ? screen / (screen - sides) : 1.0;
}

/// A place that can take a pointer which went down at the page edge. The
/// [KBackSwipeZone] puts one in the render tree so a shell can hand it a touch
/// that landed beside the page (the cutout strip).
abstract interface class KBackSwipeTarget {
  void offerPointer(PointerDownEvent event);
}

/// Answer of the surrounding shell: false where Back does something other than
/// leave the page (the selection panel collapses, a chat is restored).
class KBackSwipeScope extends InheritedWidget {
  const KBackSwipeScope({
    super.key,
    required this.canSwipe,
    required super.child,
  });

  final bool Function() canSwipe;

  static bool Function()? maybeOf(BuildContext context) =>
      context.getInheritedWidgetOfExactType<KBackSwipeScope>()?.canSwipe;

  @override
  bool updateShouldNotify(KBackSwipeScope old) => false;
}

/// The invisible strip over the page's left edge. It sits on top of the page
/// and joins the gesture arena before rows, shelves and fields, so a rightward
/// drag from it leaves the page; being translucent, taps, long presses,
/// vertical scrolls and leftward drags pass through to what lies below.
///
/// A pointer is taken only when the page may leave now ([KBackSwipeDrag]),
/// the shell allows it, and on Android the touch is not in the system's own
/// back gesture inset. A drag in progress ends when the tab holding the page
/// is hidden (its tickers stop).
class KBackSwipeZone extends StatefulWidget {
  const KBackSwipeZone({
    super.key,
    required this.drag,
    required this.pageWidth,
  });

  final KBackSwipeDrag drag;

  /// Width of the page box, for the distance the slide covers.
  final double pageWidth;

  @override
  State<KBackSwipeZone> createState() => _KBackSwipeZoneState();
}

class _KBackSwipeZoneState extends State<KBackSwipeZone>
    implements KBackSwipeTarget {
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!TickerMode.valuesOf(context).enabled) widget.drag.hide();
  }

  @override
  void offerPointer(PointerDownEvent event) {
    if (!mounted) return;
    if (Theme.of(context).platform == TargetPlatform.android &&
        event.position.dx < MediaQuery.systemGestureInsetsOf(context).left) {
      return;
    }
    widget.drag.offer(
      event,
      gestureSettings: MediaQuery.maybeGestureSettingsOf(context),
      canSwipe: KBackSwipeScope.maybeOf(context),
    );
  }

  @override
  Widget build(BuildContext context) {
    widget.drag.travel = kPageSlideFrom(context) * widget.pageWidth;
    return MetaData(
      metaData: this,
      behavior: HitTestBehavior.translucent,
      child: Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: offerPointer,
        child: const SizedBox.expand(),
      ),
    );
  }
}

/// The target a hit test found in [path], if any.
KBackSwipeTarget? backSwipeTargetIn(Iterable<HitTestEntry> path) {
  for (final entry in path) {
    final target = entry.target;
    if (target is RenderMetaData && target.metaData is KBackSwipeTarget) {
      return target.metaData as KBackSwipeTarget;
    }
  }
  return null;
}
