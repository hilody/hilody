import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/finders.dart';
import '../support/host.dart';

Widget _shelf({VoidCallback? onSeeAll, int count = 5}) => Align(
  alignment: Alignment.topCenter,
  child: KShelf(
    title: 'Albums',
    seeAllTooltip: 'See all',
    seeAllLabel: 'See all: Albums',
    onSeeAll: onSeeAll,
    itemCount: count,
    itemWidth: 140,
    height: 180,
    itemBuilder: (context, i) => ColoredBox(
      color: const Color(0xFF999999),
      child: Center(child: Text('item $i')),
    ),
  ),
);

void main() {
  for (final (name, brightness, scale) in hostVariants) {
    testWidgets('renders title and items ($name)', (tester) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          _shelf(onSeeAll: () {}),
          brightness: brightness,
          textScale: scale,
        ),
      );
      expect(find.text('Albums'), findsOneWidget);
      expect(find.text('item 0'), findsOneWidget);
      expect(byIconButton('See all'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('items have the fixed width and scroll sideways', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_shelf(count: 12)));
    expect(tester.getSize(find.text('item 0').first).width, lessThan(140));
    expect(
      tester
          .getSize(
            find
                .ancestor(
                  of: find.text('item 0'),
                  matching: find.byType(SizedBox),
                )
                .first,
          )
          .width,
      140,
    );
    expect(find.text('item 11'), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(-3000, 0));
    await tester.pumpAndSettle();
    expect(find.text('item 11'), findsOneWidget);
  });

  testWidgets('the title and the button open "see all", one button', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    final handle = tester.ensureSemantics();
    var opened = 0;
    await tester.pumpWidget(host(_shelf(onSeeAll: () => opened++)));
    expect(find.bySemanticsLabel('See all: Albums'), findsOneWidget);
    await tester.tap(find.text('Albums'));
    expect(opened, 1);
    await tester.tap(byIconButton('See all'));
    expect(opened, 2);
    handle.dispose();
  });

  testWidgets('without onSeeAll there is no button', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_shelf()));
    expect(find.byType(KIconButton), findsNothing);
  });

  testWidgets('desktop shelf with many items has no scroll buttons', (
    tester,
  ) async {
    useWindow(tester, const Size(1300, 800));
    await tester.pumpWidget(host(_shelf(count: 12, onSeeAll: () {})));
    expect(find.byType(KIconButton), findsOneWidget);
  });

  testWidgets('a mouse drag scrolls the row and a tap on an item still works', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    var taps = 0;
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topCenter,
          child: KShelf(
            title: 'Albums',
            itemCount: 12,
            itemWidth: 140,
            height: 100,
            itemBuilder: (_, i) => GestureDetector(
              onTap: () => taps++,
              child: Center(child: Text('item $i')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('item 0'));
    expect(taps, 1);
    await tester.dragFrom(
      tester.getCenter(find.text('item 0')),
      const Offset(-3000, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pumpAndSettle();
    expect(find.text('item 11'), findsOneWidget);
  });

  testWidgets('Shift + wheel scrolls the row sideways', (tester) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(host(_shelf(count: 12)));
    final position = tester
        .state<ScrollableState>(find.byType(Scrollable))
        .position;
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: tester.getCenter(find.text('item 0')));
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(find.text('item 0')),
        scrollDelta: const Offset(0, 200),
      ),
    );
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pumpAndSettle();
    expect(position.pixels, greaterThan(0));
  });

  testWidgets('the chips slot sits between the title and the row', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topCenter,
          child: KShelf(
            title: 'Added',
            itemCount: 3,
            itemWidth: 140,
            height: 100,
            below: const Text('chips'),
            itemBuilder: (_, i) => Text('item $i'),
          ),
        ),
      ),
    );
    final title = tester.getTopLeft(find.text('Added')).dy;
    final chips = tester.getTopLeft(find.text('chips')).dy;
    final row = tester.getTopLeft(find.text('item 0')).dy;
    expect(title, lessThan(chips));
    expect(chips, lessThan(row));
  });

  Widget loadingShelf({bool circle = false}) => Align(
    alignment: Alignment.topCenter,
    child: KShelf(
      title: 'Artists',
      itemCount: 0,
      itemWidth: 100,
      height: 240,
      loading: true,
      skeletonKind: circle
          ? KShelfSkeletonKind.artist
          : KShelfSkeletonKind.song,
      emptyText: 'Nothing here',
      itemBuilder: (_, i) => Text('item $i'),
    ),
  );

  testWidgets('loading draws six placeholder tiles, no items, no empty line', (
    tester,
  ) async {
    useWindow(tester, const Size(1200, 800));
    await tester.pumpWidget(host(loadingShelf()));
    expect(
      find.byType(KShelfSkeletonTile),
      findsNWidgets(KShelf.skeletonCount),
    );
    expect(find.text('Nothing here'), findsNothing);
    expect(find.text('item 0'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('loading tiles can be round', (tester) async {
    useWindow(tester, const Size(1200, 800));
    await tester.pumpWidget(host(loadingShelf(circle: true)));
    final tile = tester.widget<KShelfSkeletonTile>(
      find.byType(KShelfSkeletonTile).first,
    );
    expect(tile.kind, KShelfSkeletonKind.artist);
  });

  testWidgets('a finished empty shelf shows its line instead of the row', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topCenter,
          child: KShelf(
            title: 'Memories',
            itemCount: 0,
            itemWidth: 140,
            height: 100,
            emptyText: 'Nothing here',
            itemBuilder: (_, i) => Text('item $i'),
          ),
        ),
      ),
    );
    expect(find.text('Nothing here'), findsOneWidget);
    expect(find.byType(ListView), findsNothing);
  });

  testWidgets('an empty shelf without a line keeps a blank row of its height', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 800));
    await tester.pumpWidget(
      host(
        Align(
          alignment: Alignment.topCenter,
          child: KShelf(
            title: 'Memories',
            itemCount: 0,
            itemWidth: 140,
            height: 100,
            itemBuilder: (_, i) => Text('item $i'),
          ),
        ),
      ),
    );
    final row = find.ancestor(
      of: find.byType(ListView),
      matching: find.byType(SizedBox),
    );
    expect(tester.getSize(row.first).height, 100);
  });

  for (final (kind, filled, detail) in [
    (KShelfSkeletonKind.song, true, true),
    (KShelfSkeletonKind.album, true, false),
    (KShelfSkeletonKind.artist, false, false),
    (KShelfSkeletonKind.playlist, false, false),
  ]) {
    testWidgets('a ${kind.name} placeholder is as high as its card', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          Align(
            alignment: Alignment.topLeft,
            child: SizedBox(width: 140, child: KShelfSkeletonTile(kind: kind)),
          ),
        ),
      );
      final scaler = MediaQuery.textScalerOf(
        tester.element(find.byType(KShelfSkeletonTile)),
      );
      expect(
        tester.getSize(find.byType(KShelfSkeletonTile)).height,
        closeTo(
          140 + KGridCard.footerExtent(scaler, filled: filled, detail: detail),
          0.01,
        ),
      );
    });
  }
}
