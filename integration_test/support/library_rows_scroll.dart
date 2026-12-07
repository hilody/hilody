import 'dart:math' as math;

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Scrolls the list [list] from its top, one viewport at most per step, until
/// [target] is built, then brings the first match to the top of the viewport.
/// Lazy lists only build what is near the viewport, so the target may not
/// exist yet: the loop watches the plain finder and stops at the end of the
/// list with a failure that names [target]. A title that repeats (History)
/// is fine: the first match is used.
Future<void> scrollTo(WidgetTester tester, Finder target, Finder list) async {
  final position = tester.state<ScrollableState>(list).position;
  position.jumpTo(position.minScrollExtent);
  await tester.pump(const Duration(milliseconds: 50));
  // A lazy list grows its extent while it scrolls; the cap only guards a
  // list that never ends.
  for (var step = 0; step < 20000 && target.evaluate().isEmpty; step++) {
    final before = position.pixels;
    position.jumpTo(
      math.min(before + position.viewportDimension, position.maxScrollExtent),
    );
    await tester.pump(const Duration(milliseconds: 50));
    if (target.evaluate().isEmpty && position.pixels == before) {
      // At the end and nothing new was built: give async rows one more look.
      await tester.pump(const Duration(milliseconds: 200));
      if (target.evaluate().isEmpty && position.pixels == before) {
        throw TestFailure('Not found at the end of the list: $target');
      }
    }
  }
  if (target.evaluate().isEmpty) {
    throw TestFailure('Not found after scrolling the whole list: $target');
  }
  await Scrollable.ensureVisible(tester.firstElement(target));
  await tester.pump(const Duration(milliseconds: 50));
}
