import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/state/player_controller.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/ui/queue/queue_list.dart';
import 'package:hilody/src/playback/ui/queue/queue_row.dart';
import 'package:hilody/src/playback/ui/queue/queue_row_hooks.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/async_settle.dart';
import '../../support/ui_host.dart';
import 'queue_test_support.dart';

const _list = QueueList(size: QueueRowSize.mobile);

List<int> _ids(WidgetTester tester) => [
  for (final e in find.byType(QueueRow).evaluate())
    (e.widget as QueueRow).item.entryId,
];

void main() {
  testWidgets(
    'reordering to the top and swiping a row never hand over a pull',
    (tester) async {
      var starts = 0;
      final host = await pumpWithPlayer(
        tester,
        KPullScope(
          onStart: () {
            starts++;
            return KPullDrag.dead;
          },
          pullAtEnd: true,
          child: _list,
        ),
      );
      final handle = find.byType(ReorderableDragStartListener);
      final g = await tester.startGesture(tester.getCenter(handle.at(2)));
      await tester.pump(const Duration(milliseconds: 50));
      final distance = rowExtent() * 2;
      for (var i = 0; i < 6; i++) {
        await g.moveBy(Offset(0, -distance / 6));
        await tester.pump(const Duration(milliseconds: 90));
      }
      await tester.runAsync(g.up);
      await settleIo(tester);
      expect(starts, 0);
      final before = host.h.c.queueState.length;
      final row = find.byType(QueueRow).at(2);
      final swipe = await tester.startGesture(tester.getCenter(row));
      await tester.runAsync(() async {
        for (var i = 0; i < 2; i++) {
          await swipe.moveBy(Offset(tester.getSize(row).width * .42, 0));
        }
        await tester.pump();
        await swipe.up();
        for (var i = 0; i < 6; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await host.h.settle();
      });
      await settleIo(tester);
      expect(starts, 0);
      expect(host.h.c.queueState.length, before - 1);
      await tester.pump(const Duration(seconds: 5));
    },
  );

  testWidgets('20 000 entries build fewer than 50 rows and load few infos', (
    tester,
  ) async {
    final loader = CountingLoader();
    await pumpFakeQueue(
      tester,
      _list,
      view: fakeView(20000, current: 10000),
      loader: loader,
    );
    expect(find.byType(QueueRow).evaluate().length, lessThan(50));
    expect(loader.loaded.length, lessThanOrEqualTo(200));
    expect(loader.loaded, contains(const TrackId(10000)));
  });

  testWidgets('opens with the current row near the top, one played above', (
    tester,
  ) async {
    await pumpFakeQueue(tester, _list, view: fakeView(100, current: 40));
    final ids = _ids(tester);
    // Entry id = index + 1: the first built row is the played one above.
    expect(ids.first, 40);
    expect(tester.getTopLeft(find.byType(QueueRow).at(1)).dy, rowExtent());
  });

  testWidgets('a short queue starts at the top', (tester) async {
    await pumpFakeQueue(tester, _list, view: fakeView(3, current: 2));
    expect(_ids(tester), [1, 2, 3]);
  });

  testWidgets('rows are keyed by entry id', (tester) async {
    await pumpFakeQueue(tester, _list, view: fakeView(6, current: 0));
    for (var id = 1; id <= 6; id++) {
      expect(find.byKey(ValueKey(id)), findsOneWidget);
    }
  });

  testWidgets('tapping a row plays it; the current row does nothing', (
    tester,
  ) async {
    final host = await pumpWithPlayer(tester, _list);
    final entries = [for (final i in host.h.c.queueState.items) i.entryId];
    await host.tap(tester, find.text('T3'));
    expect(host.h.c.queueState.currentItem!.entryId, entries[3]);
    final before = host.h.engine.loads.length;
    await host.tap(tester, find.text('T3'));
    expect(host.h.c.queueState.currentItem!.entryId, entries[3]);
    expect(host.h.engine.loads.length, before);
  });

  /// Plays a drag through the list's own callbacks, in the real zone (a
  /// pointer drop would run the controller in the test's fake zone).
  Future<void> reorder(
    WidgetTester tester,
    UiHost host,
    int from,
    int to, {
    Future<void> Function()? midDrag,
  }) async {
    final list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    list.onReorderStart!(from);
    await midDrag?.call();
    await host.run(tester, () async => list.onReorderItem!(from, to));
    await settleIo(tester);
  }

  testWidgets('only the handle starts a drag', (tester) async {
    await pumpWithPlayer(tester, _list);
    final titleY = tester.getTopLeft(find.text('T2')).dy;
    // A drag on the title scrolls (or nothing): no row makes room.
    final onTitle = await tester.startGesture(
      tester.getCenter(find.text('T1')),
    );
    await onTitle.moveBy(const Offset(0, 100));
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getTopLeft(find.text('T2')).dy, titleY);
    await onTitle.cancel();
    // A drag on the handle lifts the row: the rows below close the gap.
    final handle = tester.getCenter(
      find.byType(ReorderableDragStartListener).at(0),
    );
    final onHandle = await tester.startGesture(handle);
    await tester.pump(const Duration(milliseconds: 50));
    for (var i = 0; i < 5; i++) {
      await onHandle.moveBy(const Offset(0, 40));
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.getTopLeft(find.text('T2')).dy, lessThan(titleY));
    await onHandle.cancel();
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('dropping a row moves that entry', (tester) async {
    final host = await pumpWithPlayer(tester, _list);
    final ids = [for (final i in host.h.c.queueState.items) i.entryId];
    await reorder(tester, host, 1, 3);
    final after = [for (final i in host.h.c.queueState.items) i.entryId];
    expect(after, [ids[0], ids[2], ids[3], ids[1], ids[4], ids[5]]);
  });

  testWidgets('a played row dropped below the current becomes upcoming', (
    tester,
  ) async {
    final host = await pumpWithPlayer(tester, _list);
    await host.tap(tester, find.text('T3'));
    final first = host.h.c.queueState.items.first.entryId;
    await reorder(tester, host, 0, 4);
    final q = host.h.c.queueState;
    expect(q.indexOfEntry(first), greaterThan(q.current!));
  });

  testWidgets('a drop is resolved by entry id when the queue changed', (
    tester,
  ) async {
    final host = await pumpWithPlayer(tester, _list);
    final items = host.h.c.queueState.items;
    final dragged = items[3].entryId;
    final neighbour = items[4].entryId;
    await reorder(
      tester,
      host,
      3,
      1,
      midDrag: () => host.run(tester, () async {
        // The first entry leaves while the drag is on: every index shifts,
        // and the entry at the dragged index is now another one.
        await host.h.c.remove({items[0].entryId});
      }),
    );
    final after = [for (final i in host.h.c.queueState.items) i.entryId];
    // The entry at the dragged index (the old neighbour) stays where it is.
    expect(after, [
      items[1].entryId,
      dragged,
      items[2].entryId,
      neighbour,
      items[5].entryId,
    ]);
  });

  testWidgets('with the real controller no frame shows the old order', (
    tester,
  ) async {
    final host = await pumpWithPlayer(tester, _list);
    final ids = [for (final i in host.h.c.queueState.items) i.entryId];
    final expected = [ids[0], ids[2], ids[3], ids[1], ids[4], ids[5]];
    final list = tester.widget<ReorderableListView>(
      find.byType(ReorderableListView),
    );
    list.onReorderStart!(1);
    // The drop runs in the real zone so the controller makes progress between
    // frames; every frame from the drop until the controller is idle is read.
    await tester.runAsync(() async => list.onReorderItem!(1, 3));
    await tester.pump();
    expect(_ids(tester), expected);
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
        // reuse-ok: test-real-sleep: negative-wait: every frame while the real controller works must still show the new order; read per frame
        () => Future<void>.delayed(const Duration(milliseconds: 5)),
      );
      await tester.pump();
      expect(_ids(tester), expected, reason: 'frame $i');
    }
    await settleIo(tester);
    expect(_ids(tester), expected);
    expect([for (final i in host.h.c.queueState.items) i.entryId], expected);
  });

  group('optimistic reorder', () {
    late _FakeController controller;
    late StreamController<QueueView> views;

    Future<void> pump(WidgetTester tester, {int? current}) async {
      controller = _FakeController();
      views = StreamController<QueueView>();
      addTearDown(views.close);
      await pumpFakeQueue(
        tester,
        _list,
        view: fakeView(6, current: current),
        views: views.stream,
        overrides: [playerControllerProvider.overrideWithValue(controller)],
      );
    }

    /// Drops the row at [from] at [to] through the list's own callbacks.
    void drop(WidgetTester tester, int from, int to) {
      final list = tester.widget<ReorderableListView>(
        find.byType(ReorderableListView),
      );
      list.onReorderStart!(from);
      list.onReorderItem!(from, to);
    }

    List<QueueRowRole> roles() => [
      for (final e in find.byType(QueueRow).evaluate())
        (e.widget as QueueRow).role,
    ];

    /// The controller's view after row 2 (entry id 2) moved to index 4.
    QueueView moved({int? current, int extra = 0}) {
      final v = fakeView(6 + extra, current: current);
      final items = [...v.items]..removeAt(1);
      items.insert(4, v.items[1]);
      return QueueView(items: items, current: current);
    }

    testWidgets('the dropped row is in place in the next frame', (
      tester,
    ) async {
      await pump(tester);
      drop(tester, 1, 4);
      await tester.pump();
      expect(_ids(tester), [1, 3, 4, 5, 2, 6]);
      expect(controller.moves, [(2, 4)]);
      // The controller applies the move: no frame shows another order.
      views.add(moved());
      controller.pending.single.complete();
      for (var i = 0; i < 3; i++) {
        await tester.pump();
        expect(_ids(tester), [1, 3, 4, 5, 2, 6]);
      }
      await tester.pumpAndSettle();
      expect(_ids(tester), [1, 3, 4, 5, 2, 6]);
    });

    testWidgets('a failed move shows the controller order again', (
      tester,
    ) async {
      await pump(tester);
      drop(tester, 1, 4);
      await tester.pump();
      expect(_ids(tester), [1, 3, 4, 5, 2, 6]);
      controller.pending.single.completeError(StateError('db'));
      await tester.pumpAndSettle();
      expect(_ids(tester), [1, 2, 3, 4, 5, 6]);
      expect(find.text('Could not change the queue'), findsOneWidget);
    });

    testWidgets('a change published while the move is pending still shows', (
      tester,
    ) async {
      await pump(tester);
      drop(tester, 1, 4);
      await tester.pump();
      views.add(fakeView(7));
      await tester.pump();
      await tester.pump();
      expect(_ids(tester), [1, 3, 4, 5, 2, 6, 7]);
      views.add(moved(extra: 1));
      controller.pending.single.complete();
      await tester.pumpAndSettle();
      expect(_ids(tester), [1, 3, 4, 5, 2, 6, 7]);
    });

    testWidgets('a dragged current row keeps the played rows dimmed', (
      tester,
    ) async {
      await pump(tester, current: 1);
      expect(roles().take(3), [
        QueueRowRole.played,
        QueueRowRole.current,
        QueueRowRole.upcoming,
      ]);
      drop(tester, 1, 4);
      await tester.pump();
      expect(_ids(tester), [1, 3, 4, 5, 2, 6]);
      expect(roles(), [
        QueueRowRole.played,
        QueueRowRole.played,
        QueueRowRole.played,
        QueueRowRole.played,
        QueueRowRole.current,
        QueueRowRole.upcoming,
      ]);
      // Completed with the new view: the roles stay (the playing row's
      // indicator animates for ever, so no settle).
      views.add(moved(current: 4));
      controller.pending.single.complete();
      await tester.pump();
      expect(_ids(tester), [1, 3, 4, 5, 2, 6]);
      expect(roles().indexOf(QueueRowRole.current), 4);
    });
  });
}

/// A player whose `move` finishes when the test completes [pending].
class _FakeController extends Fake implements PlayerController {
  final moves = <(int, int)>[];
  final pending = <Completer<void>>[];

  @override
  Future<void> move(int entryId, int toIndex) {
    moves.add((entryId, toIndex));
    final c = Completer<void>();
    pending.add(c);
    return c.future;
  }
}
