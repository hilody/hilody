import 'dart:math' as math;

import 'package:flutter/rendering.dart' show RenderBox, SemanticsNode;
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/ui/favorite_heart_button.dart';
import 'package:kanaru/src/online/ui/rows/online_card_cover.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'online_rows_shots.dart';

/// [e] is laid out and its left-right span meets the window. The source home
/// keeps the tabs it has loaded alive, so a card of a tab the user left is
/// still in the tree, one page to the side of the window.
bool _inWindow(Element e) {
  final box = e.renderObject;
  if (box is! RenderBox || !box.attached || !box.hasSize) return false;
  final view = View.of(e);
  final width = view.physicalSize.width / view.devicePixelRatio;
  final left = box.localToGlobal(Offset.zero).dx;
  return left + box.size.width > 0 && left < width;
}

Finder _card<T extends Widget>(bool Function(T w) test, String description) =>
    find.byElementPredicate(
      (e) => e.widget is T && test(e.widget as T) && _inWindow(e),
      description: description,
    );

/// The loaded row titled [title] on the page on screen.
Finder mediaCard(String title) => _card<KMediaCard>(
  (w) => !w.loading && w.title == title,
  'KMediaCard "$title"',
);

/// The grid or shelf card titled [title].
Finder gridCard(String title) =>
    _card<KGridCard>((w) => w.title == title, 'KGridCard "$title"');

/// Skeleton rows (a loading `KMediaCard`).
Finder get loadingRows => _card<KMediaCard>((w) => w.loading, 'skeleton rows');

/// Loaded rows.
Finder get loadedRows => _card<KMediaCard>((w) => !w.loading, 'loaded rows');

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

Element? _topPageList() {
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
  return best;
}

/// The vertical list of the page on top: the largest one a tap can reach (the
/// pages under it and the other tabs of a pager are not hit-testable).
Finder pageScrollable(WidgetTester tester) {
  final best = _topPageList();
  if (best == null) throw TestFailure('no vertical list on the page on top');
  return find.byElementPredicate((e) => e == best);
}

/// The part of the page on top a user can see and touch, in window
/// coordinates: the list's own box cut by the window and by whatever is
/// drawn over the list (a pinned tab bar, a header, a bar at the bottom).
/// What covers the list is found by hit testing down its middle line, so no
/// bar height is assumed.
Rect visiblePage(WidgetTester tester) {
  final list = _topPageList();
  if (list == null) throw TestFailure('no vertical list on the page on top');
  final box = list.renderObject! as RenderBox;
  final view = tester.view;
  final window = Offset.zero & (view.physicalSize / view.devicePixelRatio);
  final own = (box.localToGlobal(Offset.zero) & box.size).intersect(window);
  final x = own.center.dx;
  bool listAt(double y) => tester
      .hitTestOnBinding(Offset(x, y))
      .path
      .any((entry) => entry.target == box);
  var top = own.top;
  while (top < own.bottom && !listAt(top + 1)) {
    top += 2;
  }
  var bottom = own.bottom;
  while (bottom > top && !listAt(bottom - 1)) {
    bottom -= 2;
  }
  return Rect.fromLTRB(own.left, top, own.right, bottom);
}

/// The vertical span of everything [subjects] matches, in window
/// coordinates. Every subject must be built: a missing one is a test fault,
/// not a smaller subject.
({double top, double bottom}) _span(
  WidgetTester tester,
  Iterable<Finder> subjects,
) {
  double? top;
  double? bottom;
  for (final finder in subjects) {
    final count = finder.evaluate().length;
    if (count == 0) throw TestFailure('a subject is not built: $finder');
    for (var i = 0; i < count; i++) {
      final rect = tester.getRect(finder.at(i));
      top = top == null ? rect.top : math.min(top, rect.top);
      bottom = bottom == null ? rect.bottom : math.max(bottom, rect.bottom);
    }
  }
  if (top == null || bottom == null) throw TestFailure('no subject given');
  return (top: top, bottom: bottom);
}

/// The heading text [title] of a section on the page on screen.
Finder sectionTitle(String title) => find.byElementPredicate(
  (e) => e.widget is Text && (e.widget as Text).data == title && _inWindow(e),
  description: 'the heading "$title"',
);

/// The sideways row that holds [card]: its box is as high as its tallest
/// card, so it stands for the whole shelf.
Finder shelfOf(Finder card) => find
    .ancestor(
      of: card,
      matching: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axis == Axis.horizontal,
        description: 'a sideways shelf',
      ),
    )
    .first;

/// Scrolls the page so the whole of [subjects] lies in [visiblePage] when it
/// fits (its top a little below the top edge), else its top is at the top
/// edge. [subjects] must be built: reveal them first.
Future<void> frameInView(WidgetTester tester, List<Finder> subjects) async {
  const margin = 8.0;
  final span = _span(tester, subjects);
  final list = _topPageList();
  if (list == null) return;
  final position =
      ((list as StatefulElement).state as ScrollableState).position;
  final visible = visiblePage(tester);
  final fits = span.bottom - span.top <= visible.height - 2 * margin;
  // Positive moves the content down.
  final wanted = fits
      ? visible.top + margin - span.top
      : visible.top - span.top;
  // A subject already inside with room around it stays where it is.
  final inside =
      span.top >= visible.top + margin &&
      span.bottom <= visible.bottom - margin;
  if (inside && fits) return;
  position.jumpTo(
    (position.pixels - wanted).clamp(
      position.minScrollExtent,
      position.maxScrollExtent,
    ),
  );
  await tester.pump(const Duration(milliseconds: 100));
}

/// Fails unless the whole of [subjects] (at least one must be built) lies in
/// [visiblePage]: a screenshot named after a subject must show all of it.
/// [canExceed] is for a subject that cannot fit the page at all (text at 200 %
/// on a short window): then its top must be in view and the picture shows
/// what the window holds.
void expectInView(
  WidgetTester tester,
  List<Finder> subjects,
  String what, {
  bool canExceed = false,
}) {
  final span = _span(tester, subjects);
  final visible = visiblePage(tester);
  final fits = span.bottom - span.top <= visible.height;
  final reason =
      '$what spans ${span.top.toStringAsFixed(1)}..'
      '${span.bottom.toStringAsFixed(1)}, the visible page is '
      '${visible.top.toStringAsFixed(1)}..'
      '${visible.bottom.toStringAsFixed(1)}';
  expect(span.top, greaterThanOrEqualTo(visible.top - 0.5), reason: reason);
  if (canExceed && !fits) return;
  expect(span.bottom, lessThanOrEqualTo(visible.bottom + 0.5), reason: reason);
}

/// Fails unless every card [cards] matches lies whole between the left and
/// right edges of the window (a card of a shelf scrolled half out of view
/// would show cut).
void expectAcrossWindow(WidgetTester tester, List<Finder> cards, String what) {
  final view = tester.view;
  final width = view.physicalSize.width / view.devicePixelRatio;
  for (final finder in cards) {
    if (finder.evaluate().isEmpty) {
      throw TestFailure('$what: a card is not built: $finder');
    }
    final rect = tester.getRect(finder.first);
    expect(
      rect.left,
      greaterThanOrEqualTo(-0.5),
      reason: '$what: $finder is cut at the left edge (x ${rect.left})',
    );
    expect(
      rect.right,
      lessThanOrEqualTo(width + 0.5),
      reason: '$what: $finder is cut at the right edge (x ${rect.right})',
    );
  }
}

/// Frames [subjects] and takes the shot [state] of them: the whole of the
/// subjects must lie in the visible page (see [expectInView]).
Future<void> shotOf(
  WidgetTester tester,
  RowsShots shot,
  String state,
  List<Finder> subjects, {
  bool canExceed = false,
  List<Finder> whole = const [],
}) async {
  // Past the page transition, so the position checked is the one drawn.
  await settleFor(tester, 600);
  await frameInView(tester, subjects);
  expectInView(tester, subjects, 'the shot "$state"', canExceed: canExceed);
  expectAcrossWindow(tester, whole, 'the shot "$state"');
  await shot(state);
}

/// Brings [target] on screen and clear of whatever the page pins over its
/// list: `ensureVisible` leaves it at the very edge of the list, under a
/// pinned bar. It is then moved down only as far as it still fits above the
/// bottom of the visible page.
Future<void> bringOnScreen(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target.first);
  await tester.pump();
  await frameInView(tester, [target.first]);
}

/// The scroll positions of the sideways shelves on screen: a horizontal list
/// of cards that holds no vertical list (a tab pager does).
List<ScrollPosition> _shelfPositions() => [
  for (final e in find.byType(Scrollable).evaluate())
    if ((e.widget as Scrollable).axis == Axis.horizontal &&
        find
            .descendant(
              of: find.byWidget(e.widget),
              matching: find.byType(KGridCard),
            )
            .evaluate()
            .isNotEmpty &&
        !find
            .descendant(
              of: find.byWidget(e.widget),
              matching: find.byWidgetPredicate(
                (w) => w is Scrollable && w.axis == Axis.vertical,
              ),
            )
            .evaluate()
            .isNotEmpty)
      ((e as StatefulElement).state as ScrollableState).position,
];

/// Every sideways shelf on screen back to its first card.
Future<void> scrollShelvesToStart(WidgetTester tester) async {
  for (final position in _shelfPositions()) {
    position.jumpTo(0);
  }
  await settleFor(tester, 200);
}

/// Scrolls the sideways shelves on screen from their start until [target] is
/// built. A shelf builds only the cards near the window, so on a narrow
/// phone the last cards do not exist until the shelf is scrolled.
Future<bool> _scanShelves(WidgetTester tester, Finder target) async {
  const frame = Duration(milliseconds: 100);
  final shelves = _shelfPositions();
  for (final position in shelves) {
    position.jumpTo(0);
    await tester.pump(frame);
    while (target.evaluate().isEmpty &&
        position.pixels < position.maxScrollExtent - 0.5) {
      position.jumpTo(
        math.min(
          position.pixels + position.viewportDimension * 0.8,
          position.maxScrollExtent,
        ),
      );
      await tester.pump(frame);
    }
    if (target.evaluate().isNotEmpty) return true;
  }
  return false;
}

/// Scrolls the page from its top until [target] is built (scrolling a shelf
/// sideways where it needs to), then brings it on screen. Lists build
/// lazily: never assume positions.
Future<void> revealItem(WidgetTester tester, Finder target) async {
  const frame = Duration(milliseconds: 100);
  if (target.evaluate().isEmpty && !await _scanShelves(tester, target)) {
    final position =
        tester.state<ScrollableState>(pageScrollable(tester)).position
          ..jumpTo(0);
    await tester.pump(frame);
    for (var step = 0; step < 300 && target.evaluate().isEmpty; step++) {
      if (await _scanShelves(tester, target)) break;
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
  await bringOnScreen(tester, target);
}

/// The top edge of the shelf card titled [title], after bringing it on
/// screen (a card the shelf has not built has no position).
Future<double> shelfCardTop(WidgetTester tester, String title) async {
  await revealItem(tester, gridCard(title));
  return tester.getTopLeft(gridCard(title)).dy;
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
