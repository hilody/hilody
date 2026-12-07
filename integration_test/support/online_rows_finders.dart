import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderBox, SemanticsNode;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/favorite_heart_button.dart';
import 'package:kanaru/src/online/ui/rows/online_card_cover.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'online_rows_shots.dart';

/// The loaded row titled [title] on the page on screen.
Finder mediaCard(String title) => find.byWidgetPredicate(
  (w) => w is KMediaCard && !w.loading && w.title == title,
  description: 'KMediaCard "$title"',
);

/// The grid or shelf card titled [title].
Finder gridCard(String title) => find.byWidgetPredicate(
  (w) => w is KGridCard && w.title == title,
  description: 'KGridCard "$title"',
);

/// Skeleton rows (a loading `KMediaCard`).
Finder get loadingRows =>
    find.byWidgetPredicate((w) => w is KMediaCard && w.loading);

/// Loaded rows.
Finder get loadedRows =>
    find.byWidgetPredicate((w) => w is KMediaCard && !w.loading);

KMediaCard rowOf(WidgetTester tester, String title) =>
    tester.widget<KMediaCard>(mediaCard(title));

KGridCard tileOf(WidgetTester tester, String title) =>
    tester.widget<KGridCard>(gridCard(title));

/// The text block of a card (`KMediaCardText` is not exported: found by its
/// type name). Its left edge is where the title starts.
Finder textBlockIn(Finder card) => find.descendant(
  of: card,
  matching: find.byWidgetPredicate(
    (w) => w.runtimeType.toString() == 'KMediaCardText',
    description: 'the text block of a row',
  ),
);

/// Equalizer marks inside [card] (the playing mark of a cover, a number
/// column or a grid cover).
Iterable<KEqualizerIcon> barsIn(WidgetTester tester, Finder card) =>
    tester.widgetList<KEqualizerIcon>(
      find.descendant(of: card, matching: find.byType(KEqualizerIcon)),
    );

/// The one playing mark of [card]; fails when there is none or several.
KEqualizerIcon barsOf(WidgetTester tester, Finder card) {
  final marks = barsIn(tester, card).toList();
  if (marks.length != 1) {
    throw TestFailure('$card holds ${marks.length} playing marks, expected 1');
  }
  return marks.single;
}

/// Picture radius of the cover drawn in [card]; fails without a cover.
BorderRadius? coverRadiusIn(WidgetTester tester, Finder card) {
  final covers = find.descendant(
    of: card,
    matching: find.byType(OnlineCardCover),
  );
  if (covers.evaluate().length != 1) {
    throw TestFailure(
      '$card holds ${covers.evaluate().length} covers, expected 1',
    );
  }
  return tester.widget<OnlineCardCover>(covers).radius;
}

bool hasCover(Finder card) => find
    .descendant(of: card, matching: find.byType(OnlineCardCover))
    .evaluate()
    .isNotEmpty;

/// The ♥ of [card]; null when it has none.
FavoriteHeartButton? heartIn(WidgetTester tester, Finder card) {
  final hearts = find.descendant(
    of: card,
    matching: find.byType(FavoriteHeartButton),
  );
  return hearts.evaluate().isEmpty
      ? null
      : tester.widget<FavoriteHeartButton>(hearts);
}

/// Presses the ♥ of [card].
Future<void> tapHeart(WidgetTester tester, Finder card) => tester.tap(
  find.descendant(of: card, matching: find.byType(FavoriteHeartButton)),
);

/// The vertical list of the page on top: the largest one a tap can reach (the
/// pages under it and the other tabs of a pager are not hit-testable).
Finder pageScrollable(WidgetTester tester) {
  Element? best;
  var bestArea = -1.0;
  for (final e in find.byType(Scrollable).hitTestable().evaluate()) {
    if ((e.widget as Scrollable).axis != Axis.vertical) continue;
    final box = e.renderObject;
    if (box is! RenderBox || !box.hasSize) continue;
    final area = box.size.width * box.size.height;
    if (area > bestArea) {
      best = e;
      bestArea = area;
    }
  }
  if (best == null) throw TestFailure('no vertical list on the page on top');
  return find.byElementPredicate((e) => e == best);
}

/// Scrolls the page from its top until [target] is built, then brings it on
/// screen. Lists build lazily: never assume positions.
Future<void> revealItem(WidgetTester tester, Finder target) async {
  const frame = Duration(milliseconds: 100);
  if (target.evaluate().isEmpty) {
    final position =
        tester.state<ScrollableState>(pageScrollable(tester)).position
          ..jumpTo(0);
    await tester.pump(frame);
    for (var step = 0; step < 300 && target.evaluate().isEmpty; step++) {
      final at = position.pixels;
      if (at >= position.maxScrollExtent - 0.5) break;
      position.jumpTo(
        math.min(
          at + position.viewportDimension * 0.8,
          position.maxScrollExtent,
        ),
      );
      await tester.pump(frame);
    }
  }
  if (target.evaluate().isEmpty) {
    throw TestFailure('not found after scrolling the whole page: $target');
  }
  await tester.ensureVisible(target.first);
  await tester.pump(frame);
}

/// Back to the top of the page on top.
Future<void> scrollToTop(WidgetTester tester) async {
  tester.state<ScrollableState>(pageScrollable(tester)).position.jumpTo(0);
  await settleFor(tester, 200);
}

/// How many semantics nodes announce [text] (the value of a playing row).
/// Needs `ensureSemantics`, which the rig takes.
int announcing(WidgetTester tester, String text) {
  final root =
      tester.binding.renderViews.first.owner?.semanticsOwner?.rootSemanticsNode;
  if (root == null) throw TestFailure('the semantics tree is off');
  var count = 0;
  void visit(SemanticsNode node) {
    if (node.getSemanticsData().value.contains(text)) count++;
    node.visitChildren((child) {
      visit(child);
      return true;
    });
  }

  visit(root);
  return count;
}
