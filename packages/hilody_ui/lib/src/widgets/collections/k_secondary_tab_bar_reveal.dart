import 'package:flutter/rendering.dart' show RenderAbstractViewport;
import 'package:material_ui/material_ui.dart';

import '../../tokens/k_icon_size.dart';
import '../../tokens/k_motion.dart';
import '../../tokens/k_space.dart';

/// Width of one desktop `‹` / `›` button (icon + horizontal padding of
/// `KIconButton`); the selected tab is revealed past it.
const double kSecondaryTabArrowWidth = KIconSize.sm + 2 * KSpace.x2;

/// Scrolls [tabKey]'s tab fully into view by the shortest scroll (not
/// centred): at the leading edge when it lies before, else at the trailing.
/// [inset] keeps it clear of the edge buttons. Does nothing when the tab or
/// the scroll position is not attached yet.
void revealSecondaryTab({
  required ScrollController scroll,
  required GlobalKey? tabKey,
  required double inset,
  required bool animate,
}) {
  if (!scroll.hasClients) return;
  final object = tabKey?.currentContext?.findRenderObject();
  if (object == null) return;
  final viewport = RenderAbstractViewport.maybeOf(object);
  if (viewport == null) return;
  final p = scroll.position;
  final atStart = viewport.getOffsetToReveal(object, 0).offset - inset;
  final atEnd = viewport.getOffsetToReveal(object, 1).offset + inset;
  double? target;
  if (p.pixels > atStart) {
    target = atStart;
  } else if (p.pixels < atEnd) {
    target = atEnd;
  }
  if (target == null) return;
  target = target.clamp(p.minScrollExtent, p.maxScrollExtent);
  if (!animate) {
    scroll.jumpTo(target);
  } else {
    scroll.animateTo(
      target,
      duration: KMotion.normal,
      curve: Curves.easeOutCubic,
    );
  }
}
