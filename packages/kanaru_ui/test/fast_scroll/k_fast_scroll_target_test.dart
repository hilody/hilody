import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../support/host.dart';

const _row = 64.0;
const _view = Size(400, 800);

/// A header, then a fixed-extent list reporting into [target].
Widget _page(
  ScrollController scroll,
  KFastScrollTargetController target, {
  int count = 1000,
  void Function(int)? onBuild,
  Widget? pinned,
  double header = 300,
}) => CustomScrollView(
  controller: scroll,
  slivers: [
    ?pinned,
    SliverToBoxAdapter(child: SizedBox(height: header)),
    KFastScrollTarget(
      controller: target,
      itemCount: count,
      itemExtent: _row,
      sliver: SliverFixedExtentList(
        itemExtent: _row,
        delegate: SliverChildBuilderDelegate((context, i) {
          onBuild?.call(i);
          return Text('row $i');
        }, childCount: count),
      ),
    ),
  ],
);

void main() {
  _gridRectTests();
  testWidgets('reads where the list starts and its row step', (tester) async {
    useWindow(tester, _view);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final target = KFastScrollTargetController();
    await tester.pumpWidget(host(_page(scroll, target)));
    expect(target.start, 300);
    expect(target.step, _row);
    expect(target.columns, 1);
    expect(target.itemCount, 1000);
    final max = scroll.position.maxScrollExtent;
    expect([target].offsetOf(10, max), 300 + 10 * _row);
    expect([target].indexAt(300 + 10 * _row, max), 10);
    expect([target].indexAt(0, max), 0, reason: 'header over the list');
  });

  testWidgets('offsets clamp to the scroll range', (tester) async {
    useWindow(tester, _view);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final target = KFastScrollTargetController();
    await tester.pumpWidget(host(_page(scroll, target, count: 20)));
    final max = scroll.position.maxScrollExtent;
    expect([target].offsetOf(19, max), max);
    expect([target].offsetOf(0, max), 300);
    expect([target].indexAt(max + 500, max), lessThan(20));
    expect([target].indexAt(-50, max), 0);
  });

  testWidgets('a jump from the top puts the row right under a pinned bar', (
    tester,
  ) async {
    useWindow(tester, _view);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final target = KFastScrollTargetController(pinnedExtent: 56);
    await tester.pumpWidget(
      host(
        _page(
          scroll,
          target,
          pinned: SliverPersistentHeader(
            pinned: true,
            delegate: _Bar(min: 56, max: 200),
          ),
        ),
      ),
    );
    expect(target.start, 500, reason: 'bar max extent + header');
    final max = scroll.position.maxScrollExtent;
    scroll.jumpTo([target].offsetOf(40, max)!);
    await tester.pump();
    final top = tester.getTopLeft(find.text('row 40')).dy;
    final bar = tester.getBottomLeft(find.byKey(_barKey)).dy;
    expect(top, bar, reason: 'row 40 sits right under the pinned bar');
    expect([target].indexAt(scroll.offset, max), 40);
  });

  testWidgets('two targets in a row count their items together', (
    tester,
  ) async {
    useWindow(tester, _view);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final folders = KFastScrollTargetController(itemCount: 5);
    final songs = KFastScrollTargetController();
    await tester.pumpWidget(
      host(
        CustomScrollView(
          controller: scroll,
          slivers: [
            KFastScrollTarget(
              controller: folders,
              itemCount: 5,
              itemExtent: _row,
              sliver: SliverFixedExtentList(
                itemExtent: _row,
                delegate: SliverChildBuilderDelegate(
                  (context, i) => Text('dir $i'),
                  childCount: 5,
                ),
              ),
            ),
            KFastScrollTarget(
              controller: songs,
              itemCount: 500,
              itemExtent: _row,
              sliver: SliverFixedExtentList(
                itemExtent: _row,
                delegate: SliverChildBuilderDelegate(
                  (context, i) => Text('song $i'),
                  childCount: 500,
                ),
              ),
            ),
          ],
        ),
      ),
    );
    final both = [folders, songs];
    final max = scroll.position.maxScrollExtent;
    expect(songs.start, 5 * _row);
    expect(both.itemTotal, 505);
    expect(both.offsetOf(2, max), 2 * _row);
    expect(both.offsetOf(5, max), 5 * _row, reason: 'first song');
    expect(both.offsetOf(105, max), 105 * _row);
    expect(both.indexAt(105 * _row, max), 105);
    expect(both.indexAt(3 * _row, max), 3);
  });

  testWidgets('100k rows: the offset is large and exact', (tester) async {
    useWindow(tester, _view);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final target = KFastScrollTargetController();
    await tester.pumpWidget(host(_page(scroll, target, count: 100000)));
    final max = scroll.position.maxScrollExtent;
    expect([target].offsetOf(99999, max), max);
    expect([target].offsetOf(50000, max), 300 + 50000 * _row);
    scroll.jumpTo([target].offsetOf(70000, max)!);
    await tester.pump();
    expect(find.text('row 70000'), findsOneWidget);
    expect([target].indexAt(scroll.offset, max), 70000);
  });

  testWidgets('rows are not rebuilt by the wrapper on every frame', (
    tester,
  ) async {
    useWindow(tester, _view);
    final scroll = ScrollController();
    addTearDown(scroll.dispose);
    final target = KFastScrollTargetController();
    var builds = 0;
    await tester.pumpWidget(
      host(_page(scroll, target, onBuild: (_) => builds++)),
    );
    final first = builds;
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(builds, first);
  });

  test('indexAt undoes the leading padding offsetOf adds', () {
    final t = KFastScrollTargetController(itemCount: 100)
      ..start = 100
      ..step = 64
      ..leading = 40;
    for (final i in [0, 7, 99]) {
      expect([t].indexAt([t].offsetOf(i, 1e9)!, 1e9), i);
    }
  });

  test('a target not laid out yet still counts its items', () {
    final first = KFastScrollTargetController(itemCount: 10);
    final second = KFastScrollTargetController(itemCount: 100)
      ..start = 0
      ..step = 64;
    expect([first, second].itemTotal, 110);
    expect([first, second].offsetOf(5, 1e9), isNull);
    expect([first, second].offsetOf(10, 1e9), 0);
    expect([first, second].indexAt(64 * 3, 1e9), 13);
  });

  testWidgets('nothing is known before the list has rows', (tester) async {
    final target = KFastScrollTargetController();
    expect([target].offsetOf(0, 100), isNull);
    expect([target].indexAt(0, 100), isNull);
    expect([target].itemTotal, 0);
  });
}

const _barKey = ValueKey('bar');

class _Bar extends SliverPersistentHeaderDelegate {
  _Bar({required this.min, required this.max});

  final double min;
  final double max;

  @override
  double get minExtent => min;
  @override
  double get maxExtent => max;

  @override
  Widget build(BuildContext context, double shrink, bool overlaps) =>
      SizedBox(key: _barKey, height: (max - shrink).clamp(min, max));

  @override
  bool shouldRebuild(_Bar old) => false;
}

void _gridRectTests() {
  testWidgets('a grid item flashes its cell, a list row the full width', (
    tester,
  ) async {
    useWindow(tester, _view);
    final grid = KFastScrollTargetController();
    await tester.pumpWidget(
      host(
        CustomScrollView(
          slivers: [
            KCollectionGrid(
              itemCount: 30,
              mobileMinTileWidth: 100,
              desktopMinTileWidth: 100,
              spacing: 10,
              padding: const EdgeInsets.symmetric(horizontal: 20),
              footerExtent: 40,
              fastScrollTarget: grid,
              itemBuilder: (context, i) => Text('tile $i'),
            ),
          ],
        ),
      ),
    );
    expect(grid.columns, 3);
    // 3 columns in 360: cell (360 - 20) / 3 = 106.67 wide with 10 gaps.
    final cell = (360 - 2 * 10) / 3;
    final r = [grid].rowRectOf(4)!; // row 1, column 1
    expect(r.left, closeTo(20 + (cell + 10), 0.01));
    expect(r.width, closeTo(cell, 0.01));
    expect(r.top, [grid].first.rowTop(4));
    expect(r.height, closeTo(grid.step - 10, 0.01));
    expect([grid].rowRectOf(3)!.left, 20, reason: 'first column');

    final list = KFastScrollTargetController(itemCount: 5)..step = _row;
    final lr = [list].rowRectOf(2)!;
    expect(lr.left, isNull);
    expect(lr.width, isNull);
    expect(lr.height, _row);
  });
}
