import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

const _frame = Duration(milliseconds: 50);

/// Frames a loading row may take before the scroll gives up (50 ms each).
const _loadingFrames = 400;

/// Frames the extent must stay unchanged, with nothing loading, before the
/// end of a list counts as the end (50 ms each).
const _quietFrames = 20;

/// Scrolls the list [list] from its top, one viewport at most per step, until
/// [target] is built, then brings the first match to the top of the viewport.
///
/// Lazy lists only build what is near the viewport, and song rows show a
/// placeholder until their window is read: after every step the loop waits
/// until nothing matches [loading] (or [target] appeared), so it never walks
/// past a row that is still a placeholder. The end of the list counts only
/// when nothing is loading and the scroll extent has stopped growing for a
/// while (a later page may still be appended). A failure names [target]. A
/// title that repeats (History) is fine: the first match is used.
Future<void> scrollTo(
  WidgetTester tester,
  Finder target,
  Finder list, {
  Finder? loading,
}) async {
  final position = tester.state<ScrollableState>(list).position;
  Future<void> waitLoaded() async {
    if (loading == null) return;
    for (var i = 0; loading.evaluate().isNotEmpty; i++) {
      if (target.evaluate().isNotEmpty) return;
      if (i >= _loadingFrames) {
        throw TestFailure('Rows still loading while looking for $target');
      }
      await tester.pump(_frame);
    }
  }

  /// True when the end of the list moved or the target appeared.
  Future<bool> endMoved() async {
    final extent = position.maxScrollExtent;
    for (var i = 0; i < _quietFrames; i++) {
      await tester.pump(_frame);
      await waitLoaded();
      if (target.evaluate().isNotEmpty || position.maxScrollExtent != extent) {
        return true;
      }
    }
    return false;
  }

  position.jumpTo(position.minScrollExtent);
  await tester.pump(_frame);
  await waitLoaded();
  // A lazy list grows its extent while it scrolls; the cap only guards a
  // list that never ends.
  for (var step = 0; step < 20000 && target.evaluate().isEmpty; step++) {
    final before = position.pixels;
    position.jumpTo(
      math.min(before + position.viewportDimension, position.maxScrollExtent),
    );
    await tester.pump(_frame);
    await waitLoaded();
    if (target.evaluate().isNotEmpty) break;
    if (position.pixels == before && !await endMoved()) {
      throw TestFailure('Not found at the end of the list: $target');
    }
  }
  if (target.evaluate().isEmpty) {
    throw TestFailure('Not found after scrolling the whole list: $target');
  }
  await Scrollable.ensureVisible(tester.firstElement(target));
  await tester.pump(_frame);
}
