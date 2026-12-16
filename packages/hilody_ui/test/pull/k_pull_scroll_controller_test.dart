import 'package:flutter/foundation.dart' show defaultTargetPlatform;
import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

class _FakeDrag implements KPullDrag {
  _FakeDrag({this.acceptUpdate});

  final double Function(double dp)? acceptUpdate;
  final List<double> updates = [];
  double total = 0;
  double? endVelocity;
  int endCalls = 0;
  int cancelCalls = 0;
  bool _alive = true;

  @override
  bool get alive => _alive;

  @override
  double update(double dp) {
    if (!_alive) return 0;
    final moved = acceptUpdate?.call(dp) ?? dp;
    updates.add(moved);
    total += moved;
    return moved;
  }

  @override
  void end(double dpPerSecond) {
    if (!_alive) return;
    _alive = false;
    endCalls++;
    endVelocity = dpPerSecond;
  }

  @override
  void cancel() {
    if (!_alive) return;
    _alive = false;
    cancelCalls++;
  }
}

final _platforms = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

void main() {
  Widget buildList({
    required ScrollController controller,
    required double contentHeight,
    bool withScope = true,
    bool end = false,
    ScrollPhysics? physics,
    KPullDrag Function()? onStart,
  }) {
    final scrollView = CustomScrollView(
      key: ValueKey(controller),
      controller: controller,
      physics:
          physics ??
          const AlwaysScrollableScrollPhysics(parent: ScrollPhysics()),
      slivers: [SliverToBoxAdapter(child: SizedBox(height: contentHeight))],
    );
    final configured = Builder(
      builder: (context) {
        final behavior = ScrollConfiguration.of(context);
        return ScrollConfiguration(
          behavior: behavior.copyWith(
            dragDevices: {...behavior.dragDevices, PointerDeviceKind.mouse},
          ),
          child: scrollView,
        );
      },
    );
    return host(
      SizedBox(
        width: 390,
        height: 600,
        child: withScope
            ? KPullScope(
                pullAtEnd: end,
                onStart: onStart ?? () => KPullDrag.dead,
                child: configured,
              )
            : configured,
      ),
    );
  }

  testWidgets(
    'changing physics absorbs the position and cancels after layout',
    (tester) async {
      final c = KPullScrollController();
      addTearDown(c.dispose);
      final drag = _FakeDrag();
      Widget list(ScrollPhysics physics) => buildList(
        controller: c,
        contentHeight: 2000,
        physics: physics,
        onStart: () => drag,
      );
      await tester.pumpWidget(list(const ClampingScrollPhysics()));
      final old = c.position;
      final g = await tester.startGesture(const Offset(190, 200));
      await g.moveBy(const Offset(0, 30));
      await g.moveBy(const Offset(0, 80));
      await tester.pump();
      expect(drag.total, lessThan(0));
      expect(drag.cancelCalls, 0);
      var checked = false;
      tester.binding.addPostFrameCallback((_) {
        expect(c.position, isNot(same(old)));
        expect(drag.cancelCalls, 0);
        checked = true;
      });
      await tester.pumpWidget(list(const BouncingScrollPhysics()));
      expect(checked, isTrue);
      expect(drag.cancelCalls, 1);
      await g.up();
      await tester.pumpAndSettle();
      expect(drag.cancelCalls, 1);
    },
    variant: _platforms,
  );

  testWidgets('a rejected pull bounces exactly as far as ordinary scrolling', (
    tester,
  ) async {
    Future<double> overscroll(bool end) async {
      final c = KPullScrollController();
      addTearDown(c.dispose);
      await tester.pumpWidget(
        buildList(
          controller: c,
          contentHeight: 2000,
          end: end,
          onStart: () => _FakeDrag(acceptUpdate: (_) => 0),
        ),
      );
      c.jumpTo(c.position.maxScrollExtent);
      final finger = await tester.startGesture(const Offset(190, 300));
      for (var i = 0; i < 7; i++) {
        await finger.moveBy(const Offset(0, -15));
        await tester.pump(const Duration(milliseconds: 16));
      }
      final distance = c.offset - c.position.maxScrollExtent;
      await finger.up();
      await tester.pumpAndSettle();
      return distance;
    }

    final baseline = await overscroll(false);
    if (defaultTargetPlatform == TargetPlatform.iOS) {
      expect(baseline, greaterThan(0));
    }
    expect(await overscroll(true), baseline);
  }, variant: _platforms);

  for (final scenario in [
    'reverse',
    'fits',
    'approach',
    'overflow',
    'dispose',
    'bounce',
  ]) {
    testWidgets('end pull: $scenario', (tester) async {
      final c = KPullScrollController();
      addTearDown(c.dispose);
      final drag = _FakeDrag(
        acceptUpdate: scenario == 'overflow' ? (_) => 0 : null,
      );
      var starts = 0;
      await tester.pumpWidget(
        buildList(
          controller: c,
          contentHeight: scenario == 'fits' ? 100 : 2000,
          end: true,
          onStart: () {
            starts++;
            return drag;
          },
        ),
      );
      final end = c.position.maxScrollExtent;
      c.jumpTo(end - (scenario == 'approach' || scenario == 'bounce' ? 30 : 0));
      Future<TestGesture> move(double dy) async {
        final g = await tester.startGesture(const Offset(190, 300));
        await g.moveBy(Offset(0, dy.sign * 25));
        await g.moveBy(Offset(0, dy - dy.sign * 25));
        await tester.pump();
        return g;
      }

      var g = await move(scenario == 'fits' ? 50 : -150);
      if (scenario == 'bounce') {
        expect(starts, 0);
        await g.up();
        if (defaultTargetPlatform == TargetPlatform.iOS) {
          expect(c.offset, greaterThan(end));
        }
        if (defaultTargetPlatform == TargetPlatform.android) {
          await tester.pumpAndSettle();
        }
        g = await move(-150);
        expect(drag.total, 150);
      } else if (scenario == 'fits') {
        expect(drag.total, -50);
        await g.moveBy(const Offset(0, -120));
        expect(drag.total, 70);
      } else if (scenario == 'approach') {
        expect(starts, 0);
        await g.up();
        await tester.pumpAndSettle();
        expect(c.offset, end);
        return;
      } else if (scenario == 'overflow') {
        expect(starts, 1);
        expect(
          c.offset,
          defaultTargetPlatform == TargetPlatform.iOS
              ? greaterThan(end)
              : equals(end),
        );
      } else if (scenario == 'dispose') {
        expect(drag.total, 150);
        await tester.pumpWidget(const SizedBox());
        await tester.pump();
        expect(drag.cancelCalls, 1);
      } else {
        expect(drag.total, 150);
        await g.moveBy(const Offset(0, 190));
        expect(drag.total, 0);
        expect(c.offset, end - 40);
      }
      await g.up();
      await tester.pumpAndSettle();
    }, variant: _platforms);
  }
  testWidgets('(a) at top, finger down 150 delivers 150 dp including slop', (
    tester,
  ) async {
    final c = KPullScrollController();
    addTearDown(c.dispose);
    _FakeDrag? drag;
    await tester.pumpWidget(
      buildList(
        controller: c,
        contentHeight: 2000,
        onStart: () => drag = _FakeDrag(),
      ),
    );

    final g = await tester.startGesture(const Offset(195, 200));
    for (var i = 0; i < 10; i++) {
      await g.moveBy(const Offset(0, 15));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump();

    expect(drag, isNotNull);
    expect(drag!.total, closeTo(-150, 1e-3));
    expect(c.offset, 0);
  }, variant: _platforms);

  testWidgets('(b) at top, swipe up 80 scrolls without creating a drag', (
    tester,
  ) async {
    final c = KPullScrollController();
    addTearDown(c.dispose);
    var starts = 0;
    await tester.pumpWidget(
      buildList(
        controller: c,
        contentHeight: 2000,
        onStart: () {
          starts++;
          return _FakeDrag();
        },
      ),
    );

    final g = await tester.startGesture(const Offset(195, 400));
    for (var i = 0; i < 8; i++) {
      await g.moveBy(const Offset(0, -10));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump();

    expect(starts, 0);
    expect(c.offset, greaterThan(0));
  }, variant: _platforms);

  testWidgets('(c) started at offset 20, finger down 180 gives 160 dp', (
    tester,
  ) async {
    final c = KPullScrollController();
    addTearDown(c.dispose);
    _FakeDrag? drag;
    await tester.pumpWidget(
      buildList(
        controller: c,
        contentHeight: 2000,
        onStart: () => drag = _FakeDrag(),
      ),
    );
    c.jumpTo(20);
    await tester.pump();

    final g = await tester.startGesture(const Offset(195, 200));
    for (var i = 0; i < 12; i++) {
      await g.moveBy(const Offset(0, 15));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump();

    expect(c.offset, 0);
    expect(drag, isNotNull);
    expect(drag!.total, closeTo(-160, 1e-3));
  }, variant: _platforms);

  testWidgets('(d) started at 300, fling down never creates a pull', (
    tester,
  ) async {
    final c = KPullScrollController();
    addTearDown(c.dispose);
    var starts = 0;
    await tester.pumpWidget(
      buildList(
        controller: c,
        contentHeight: 2000,
        onStart: () {
          starts++;
          return _FakeDrag();
        },
      ),
    );
    c.jumpTo(300);
    await tester.pump();

    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 150),
      2000,
    );
    await tester.pumpAndSettle();

    expect(starts, 0);
    expect(c.offset, 0);
  }, variant: _platforms);

  testWidgets('(e) started at -0.5 or 1e-7 pulls immediately', (tester) async {
    for (final startOffset in [-0.5, 1e-7]) {
      final c = KPullScrollController();
      addTearDown(c.dispose);
      _FakeDrag? drag;
      await tester.pumpWidget(
        buildList(
          controller: c,
          contentHeight: 2000,
          onStart: () => drag = _FakeDrag(),
        ),
      );
      c.position.correctPixels(startOffset);
      await tester.pump();

      final g = await tester.startGesture(const Offset(195, 200));
      for (var i = 0; i < 6; i++) {
        await g.moveBy(const Offset(0, 15));
        await tester.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await tester.pump();

      expect(drag, isNotNull);
      expect(drag!.total, lessThan(-50));
    }
  }, variant: _platforms);

  testWidgets(
    '(f) down 60 then up 100 gives panel back, scrolls, and keeps fling',
    (tester) async {
      final c = KPullScrollController();
      addTearDown(c.dispose);
      _FakeDrag? drag;
      await tester.pumpWidget(
        buildList(
          controller: c,
          contentHeight: 2000,
          onStart: () => drag = _FakeDrag(),
        ),
      );

      final g = await tester.startGesture(const Offset(195, 300));
      for (var i = 0; i < 4; i++) {
        await g.moveBy(const Offset(0, 15));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(drag, isNotNull);
      expect(drag!.total, closeTo(-60, 1e-3));

      for (var i = 0; i < 5; i++) {
        await g.moveBy(
          const Offset(0, -20),
          timeStamp: Duration(milliseconds: 100 + (i + 1) * 8),
        );
        await tester.pump(const Duration(milliseconds: 8));
      }
      expect(drag!.total, closeTo(0, 1e-3));
      final pixelsAtUp = c.offset;
      expect(pixelsAtUp, greaterThan(0));

      await g.up(timeStamp: const Duration(milliseconds: 148));
      expect(drag!.endCalls, 1);
      expect(drag!.endVelocity, 0);

      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 16));
      expect(c.offset, greaterThan(pixelsAtUp));
    },
    variant: _platforms,
  );

  testWidgets('(g) at top, up 30 then down 80 gives 80 - pixelsAfterUp', (
    tester,
  ) async {
    final c = KPullScrollController();
    addTearDown(c.dispose);
    _FakeDrag? drag;
    await tester.pumpWidget(
      buildList(
        controller: c,
        contentHeight: 2000,
        onStart: () => drag = _FakeDrag(),
      ),
    );

    final g = await tester.startGesture(const Offset(195, 300));
    await g.moveBy(const Offset(0, -15));
    await g.moveBy(const Offset(0, -15));
    await tester.pump();
    final pixelsAfterUp = c.offset;
    expect(pixelsAfterUp, greaterThan(0));

    for (var i = 0; i < 4; i++) {
      await g.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pump();

    expect(c.offset, 0);
    expect(drag, isNotNull);
    expect(drag!.total, closeTo(-(80 - pixelsAfterUp), 1e-3));
  }, variant: _platforms);

  testWidgets('(h) release after pulling passes velocity and stops list', (
    tester,
  ) async {
    final c = KPullScrollController();
    addTearDown(c.dispose);
    _FakeDrag? drag;
    await tester.pumpWidget(
      buildList(
        controller: c,
        contentHeight: 2000,
        onStart: () => drag = _FakeDrag(),
      ),
    );

    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, 120),
      1000,
    );
    await tester.pump(const Duration(milliseconds: 32));

    expect(drag, isNotNull);
    expect(drag!.endCalls, 1);
    expect(drag!.endVelocity, lessThan(-100));
    expect(c.offset, 0);
  }, variant: _platforms);

  testWidgets('(i) jumpTo during a pull cancels the drag once', (tester) async {
    final c = KPullScrollController();
    addTearDown(c.dispose);
    _FakeDrag? drag;
    await tester.pumpWidget(
      buildList(
        controller: c,
        contentHeight: 2000,
        onStart: () => drag = _FakeDrag(),
      ),
    );

    final g = await tester.startGesture(const Offset(195, 200));
    for (var i = 0; i < 4; i++) {
      await g.moveBy(const Offset(0, 15));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(drag, isNotNull);
    final before = drag!.total;

    c.jumpTo(50);
    await tester.pump();
    expect(drag!.cancelCalls, 1);

    await g.moveBy(const Offset(0, 40));
    await g.up();
    await tester.pump();
    expect(drag!.total, before);
    expect(drag!.cancelCalls, 1);
  }, variant: _platforms);

  testWidgets('(j) fitting content pulls down and ignores up without bounce', (
    tester,
  ) async {
    final c = KPullScrollController();
    addTearDown(c.dispose);
    _FakeDrag? drag;
    await tester.pumpWidget(
      buildList(
        controller: c,
        contentHeight: 200,
        onStart: () => drag = _FakeDrag(),
      ),
    );

    final up = await tester.startGesture(const Offset(195, 300));
    for (var i = 0; i < 5; i++) {
      await up.moveBy(const Offset(0, -15));
      await tester.pump(const Duration(milliseconds: 16));
    }
    expect(c.offset, 0);
    await up.up();
    await tester.pump();
    expect(drag, isNull);

    final down = await tester.startGesture(const Offset(195, 200));
    for (var i = 0; i < 6; i++) {
      await down.moveBy(const Offset(0, 15));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await down.up();
    await tester.pump();
    expect(drag, isNotNull);
    expect(drag!.total, closeTo(-90, 1e-3));
    expect(c.offset, 0);
  }, variant: _platforms);

  testWidgets(
    '(k) mouse pulls fitting content and never moves scrolling content',
    (tester) async {
      // Fitting content: mouse pulls, no fling velocity on release.
      final fitCtrl = KPullScrollController();
      addTearDown(fitCtrl.dispose);
      _FakeDrag? fitDrag;
      await tester.pumpWidget(
        buildList(
          controller: fitCtrl,
          contentHeight: 200,
          onStart: () => fitDrag = _FakeDrag(),
        ),
      );
      final g1 = await tester.startGesture(
        const Offset(195, 200),
        kind: PointerDeviceKind.mouse,
      );
      for (var i = 0; i < 6; i++) {
        await g1.moveBy(const Offset(0, 15));
        await tester.pump(const Duration(milliseconds: 8));
      }
      await g1.up();
      await tester.pump();
      expect(fitDrag, isNotNull);
      expect(fitDrag!.total, closeTo(-90, 1e-3));
      expect(fitDrag!.endVelocity, 0);

      // Scrolling content: mouse drag and fast mouse fling do nothing.
      final scrollCtrl = KPullScrollController();
      addTearDown(scrollCtrl.dispose);
      var starts = 0;
      await tester.pumpWidget(
        buildList(
          controller: scrollCtrl,
          contentHeight: 2000,
          onStart: () {
            starts++;
            return _FakeDrag();
          },
        ),
      );
      scrollCtrl.jumpTo(50);
      await tester.pump();

      final g2 = await tester.startGesture(
        const Offset(195, 300),
        kind: PointerDeviceKind.mouse,
      );
      for (var i = 0; i < 5; i++) {
        await g2.moveBy(const Offset(0, -25));
        await tester.pump(const Duration(milliseconds: 6));
      }
      await g2.up();
      await tester.pump(const Duration(milliseconds: 50));
      expect(starts, 0);
      expect(scrollCtrl.offset, 50);
    },
    variant: _platforms,
  );

  testWidgets('(l) trackpad only scrolls and never pulls', (tester) async {
    final c = KPullScrollController();
    addTearDown(c.dispose);
    var starts = 0;
    await tester.pumpWidget(
      buildList(
        controller: c,
        contentHeight: 2000,
        onStart: () {
          starts++;
          return _FakeDrag();
        },
      ),
    );
    c.jumpTo(40);
    await tester.pump();

    final g = await tester.startGesture(
      const Offset(195, 200),
      kind: PointerDeviceKind.trackpad,
    );
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await tester.pumpAndSettle();

    expect(starts, 0);
    expect(c.offset, 0);
  }, variant: _platforms);

  testWidgets('(m) without a scope matches a plain ScrollController', (
    tester,
  ) async {
    final pullCtrl = KPullScrollController();
    final plainCtrl = ScrollController();
    addTearDown(() {
      pullCtrl.dispose();
      plainCtrl.dispose();
    });

    await tester.pumpWidget(
      buildList(controller: pullCtrl, contentHeight: 2000, withScope: false),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -120));
    await tester.pumpAndSettle();
    final pullOffset = pullCtrl.offset;

    await tester.pumpWidget(
      buildList(controller: plainCtrl, contentHeight: 2000, withScope: false),
    );
    await tester.drag(find.byType(CustomScrollView), const Offset(0, -120));
    await tester.pumpAndSettle();
    expect(pullOffset, closeTo(plainCtrl.offset, 1e-6));
  }, variant: _platforms);

  testWidgets('(n) shrinking from scrolling to fitting updates the next drag', (
    tester,
  ) async {
    final c = KPullScrollController();
    addTearDown(c.dispose);
    var starts = 0;
    await tester.pumpWidget(
      buildList(
        controller: c,
        contentHeight: 2000,
        onStart: () {
          starts++;
          return _FakeDrag();
        },
      ),
    );

    // First drag: mouse on scrolling content does nothing.
    final g1 = await tester.startGesture(
      const Offset(195, 200),
      kind: PointerDeviceKind.mouse,
    );
    await g1.moveBy(const Offset(0, 60));
    await g1.up();
    await tester.pump();
    expect(starts, 0);

    // Content shrinks to fit.
    await tester.pumpWidget(
      buildList(
        controller: c,
        contentHeight: 200,
        onStart: () {
          starts++;
          return _FakeDrag();
        },
      ),
    );
    await tester.pump();

    // Second drag: mouse on fitting content now pulls.
    final g2 = await tester.startGesture(
      const Offset(195, 200),
      kind: PointerDeviceKind.mouse,
    );
    for (var i = 0; i < 4; i++) {
      await g2.moveBy(const Offset(0, 15));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await g2.up();
    await tester.pump();
    expect(starts, 1);
  }, variant: _platforms);

  testWidgets('(o) range-edge drag returning 0 leaves delta to the list', (
    tester,
  ) async {
    final c = KPullScrollController();
    addTearDown(c.dispose);
    var overscrollTotal = 0.0;
    await tester.pumpWidget(
      NotificationListener<OverscrollNotification>(
        onNotification: (n) {
          overscrollTotal += n.overscroll;
          return false;
        },
        child: buildList(
          controller: c,
          contentHeight: 2000,
          onStart: () => _FakeDrag(acceptUpdate: (_) => 0),
        ),
      ),
    );

    final g = await tester.startGesture(const Offset(195, 200));
    for (var i = 0; i < 6; i++) {
      await g.moveBy(const Offset(0, 15));
      await tester.pump(const Duration(milliseconds: 16));
    }
    final offsetDuringDrag = c.offset;
    await g.up();
    await tester.pumpAndSettle();

    if (defaultTargetPlatform == TargetPlatform.iOS) {
      expect(offsetDuringDrag, lessThan(0));
    } else {
      expect(offsetDuringDrag, 0);
      expect(overscrollTotal, lessThan(0));
    }
  }, variant: _platforms);

  testWidgets(
    '(p) drag started scrolled and flung past top ends with velocity 0',
    (tester) async {
      final c = KPullScrollController();
      addTearDown(c.dispose);
      _FakeDrag? drag;
      await tester.pumpWidget(
        buildList(
          controller: c,
          contentHeight: 2000,
          onStart: () => drag = _FakeDrag(),
        ),
      );
      c.jumpTo(30);
      await tester.pump();

      final g = await tester.startGesture(const Offset(195, 200));
      for (var i = 1; i <= 4; i++) {
        await g.moveBy(
          const Offset(0, 17.5),
          timeStamp: Duration(milliseconds: i * 8),
        );
        await tester.pump(const Duration(milliseconds: 8));
      }
      await g.up(timeStamp: const Duration(milliseconds: 36));
      await tester.pump();

      expect(c.offset, 0);
      expect(drag, isNotNull);
      expect(drag!.total, closeTo(-40, 1e-3));
      expect(drag!.endCalls, 1);
      expect(drag!.endVelocity, 0);
    },
    variant: _platforms,
  );

  testWidgets(
    '(q) dead drag does not swallow upward movement back into the list',
    (tester) async {
      final c = KPullScrollController();
      addTearDown(c.dispose);
      _FakeDrag? drag;
      await tester.pumpWidget(
        buildList(
          controller: c,
          contentHeight: 2000,
          onStart: () => drag = _FakeDrag(),
        ),
      );

      final g = await tester.startGesture(const Offset(195, 300));
      for (var i = 0; i < 4; i++) {
        await g.moveBy(const Offset(0, 15));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(drag, isNotNull);
      expect(drag!.total, closeTo(-60, 1e-3));

      // Kill the drag (as Back or goTo does) while the finger is still down.
      drag!.cancel();
      expect(drag!.alive, isFalse);

      // Moving back up must scroll the list instead of being swallowed.
      for (var i = 0; i < 5; i++) {
        await g.moveBy(const Offset(0, -10));
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(c.offset, closeTo(50, 1e-3));

      await g.up();
      await tester.pumpAndSettle();
    },
    variant: _platforms,
  );
}
