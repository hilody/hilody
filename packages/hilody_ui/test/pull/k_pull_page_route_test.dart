import 'package:flutter/gestures.dart' show PointerDeviceKind;
import 'package:flutter/physics.dart' show SpringSimulation;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

const _page = ValueKey('page');
const _behind = ValueKey('behind');
const _button = ValueKey('button');
const _header = Offset(120, 28);
const _phone = Size(400, 800);
const _wide = Size(600, 800);
const _frame = Duration(milliseconds: 16);

void _size(WidgetTester t) {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = _phone;
  addTearDown(t.view.resetDevicePixelRatio);
  addTearDown(t.view.resetPhysicalSize);
}

class _Fixture {
  _Fixture(this.t);
  final WidgetTester t;
  final nav = GlobalKey<NavigatorState>();
  final scroll = KPullScrollController();
  final tickers = <bool>[];
  int behindTaps = 0;
  int taps = 0;
  late KPullPageRoute<String> route;
  late Future<String?> result;
  late Animation<double> animation;
  final reduce = ValueNotifier(false);

  Future<void> open({
    double? boxFromWidth,
    bool settle = true,
    bool reduced = false,
    bool wide = false,
    bool list = false,
    bool canPop = true,
  }) async {
    _size(t);
    if (wide) t.view.physicalSize = _wide;
    addTearDown(scroll.dispose);
    addTearDown(reduce.dispose);
    reduce.value = reduced;
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        builder: (context, child) => ValueListenableBuilder(
          valueListenable: reduce,
          builder: (context, value, _) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: value),
            child: child!,
          ),
        ),
        home: Builder(
          builder: (context) {
            final enabled = TickerMode.valuesOf(context).enabled;
            if (tickers.isEmpty || tickers.last != enabled) {
              tickers.add(enabled);
            }
            return GestureDetector(
              key: _behind,
              behavior: HitTestBehavior.opaque,
              onTap: () => behindTaps++,
            );
          },
        ),
      ),
    );
    route = KPullPageRoute<String>(
      boxFromWidth: boxFromWidth,
      barrierLabel: 'Page',
      builder: (context) {
        KPullDrag start() => KPullPageRoute.startPullOf(context);
        return KModalEscScope(
          child: PopScope<String>(
            canPop: canPop,
            child: KPullScope(
              onStart: start,
              pulling: KPullPageRoute.pullingOf(context),
              child: Column(
                key: _page,
                children: [
                  KPullArea(
                    onStart: start,
                    child: const SizedBox(height: 56, width: double.infinity),
                  ),
                  GestureDetector(
                    key: _button,
                    behavior: HitTestBehavior.opaque,
                    onTap: () => taps++,
                    child: const SizedBox(width: 120, height: 44),
                  ),
                  Expanded(
                    child: list
                        ? ListView(
                            controller: scroll,
                            children: const [SizedBox(height: 2000)],
                          )
                        : const ColoredBox(color: Color(0xFFCCCCCC)),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
    result = nav.currentState!.push(route);
    animation = route.animation!;
    await t.pump();
    if (settle) await t.pumpAndSettle();
  }

  double get value => animation.value;
  void position(double dy) {
    expect(value, closeTo(1 - dy / t.view.physicalSize.height, 1e-6));
    expect(t.getTopLeft(find.byKey(_page)).dy, closeTo(dy, 1e-5));
  }

  Future<TestGesture> pull(
    double dy, {
    Offset from = _header,
    PointerDeviceKind kind = PointerDeviceKind.touch,
  }) async {
    final gesture = await t.startGesture(from, kind: kind);
    await move(gesture, dy);
    return gesture;
  }

  Future<void> move(TestGesture gesture, double dy) async {
    await gesture.moveBy(Offset(0, dy));
    await t.pump();
  }

  Future<void> gone() async {
    await t.pumpAndSettle();
    expect(value, 0);
    expect(find.byKey(_page, skipOffstage: false), findsNothing);
    await t.tapAt(_header);
    await t.pump();
    expect(behindTaps, 1);
  }
}

void main() {
  testWidgets('disposing a route before installation is safe', (t) async {
    final route = KPullPageRoute<void>(builder: (_) => const SizedBox());
    expect(route.dispose, returnsNormally);
  });

  testWidgets('only cancelling the finger that started the pull stops it', (
    t,
  ) async {
    final f = _Fixture(t);
    await f.open();
    final resting = await t.startGesture(
      t.getCenter(find.byKey(_button)),
      pointer: 91,
    );
    final pulling = await f.pull(80);
    f.position(80);
    await resting.cancel();
    await t.pump();
    expect(f.route.pulling.value, isTrue);
    await f.move(pulling, 70);
    f.position(150);
    await pulling.cancel();
    await t.pumpAndSettle();
    expect(f.route.pulling.value, isFalse);
    f.position(0);
  });

  const distance = KPanelFeel.commitDistance;
  const fling = KPanelFeel.commitFling;
  for (final (dy, speed, closes) in [
    (distance - 1, -fling + 1, false),
    (distance, 0.0, true),
    (distance / 2, -fling, true),
    (distance + 1, fling, false),
  ]) {
    testWidgets('release at $dy dp and $speed dp/s closes $closes', (t) async {
      final f = _Fixture(t);
      await f.open();
      final scope = KPullScope.maybeOf(t.element(find.byKey(_page)))!;
      final drag = scope.start();
      expect(scope.pulling, same(f.route.pulling));
      expect(scope.pulling!.value, isTrue);
      drag.update(-dy);
      await t.pump();
      f.position(dy);
      drag.end(speed);
      expect(scope.pulling!.value, isFalse);
      await t.pump();
      if (closes) {
        await t.pump(_frame);
        final spring = SpringSimulation(
          KPanelFeel.openClose,
          1 - dy / _phone.height,
          0,
          speed / _phone.height,
        );
        expect(f.value, closeTo(spring.x(.016), 1e-6));
        await f.gone();
      } else {
        await t.pumpAndSettle();
        f.position(0);
      }
    });
  }

  testWidgets('the page travels to the bottom and back in one pull', (t) async {
    final f = _Fixture(t);
    await f.open();
    final finger = await f.pull(_phone.height);
    f.position(_phone.height);
    expect(f.route.isCurrent, isTrue);
    await f.move(finger, -_phone.height);
    f.position(0);
    await finger.up();
    await t.pumpAndSettle();
    f.position(0);
  });

  for (final close in ['Back', 'Esc', 'removeRoute']) {
    testWidgets('$close during a pull finishes at zero', (t) async {
      final f = _Fixture(t);
      await f.open();
      final finger = await f.pull(140);
      f.position(140);
      // Navigator cancels pointers asynchronously after navigation. The drag
      // must already be dead when the reverse transition or removal starts.
      bool? pullingAtClose;
      f.animation.addStatusListener((status) {
        pullingAtClose ??= f.route.pulling.value;
      });
      switch (close) {
        case 'Back':
          await t.binding.handlePopRoute();
        case 'Esc':
          await t.sendKeyEvent(LogicalKeyboardKey.escape);
        case 'removeRoute':
          f.nav.currentState!.removeRoute(f.route);
      }
      await t.pump();
      expect(pullingAtClose, isFalse);
      expect(f.route.pulling.value, isFalse);
      await f.move(finger, -100);
      expect(f.value, lessThanOrEqualTo(1 - 140 / _phone.height));
      await f.gone();
      await finger.up();
    });
  }

  testWidgets('a second pointer cannot take over or cancel the first', (
    t,
  ) async {
    final f = _Fixture(t);
    await f.open();
    final first = await f.pull(80);
    final second = await f.pull(60, from: const Offset(180, 300));
    f.position(80);
    await second.cancel();
    await t.pump();
    f.position(80);
    expect(f.route.pulling.value, isTrue);
    await f.move(first, 70);
    f.position(150);
    await first.up();
    await f.gone();
  });

  testWidgets('cancelling a fast 150 dp pull springs back', (t) async {
    final f = _Fixture(t);
    await f.open();
    final finger = await t.startGesture(_header);
    for (var i = 1; i <= 5; ++i) {
      await finger.moveBy(
        const Offset(0, 30),
        timeStamp: Duration(milliseconds: i * 10),
      );
    }
    await t.pump();
    f.position(150);
    await finger.cancel(timeStamp: const Duration(milliseconds: 51));
    await t.pump();
    expect(f.route.pulling.value, isFalse);
    await t.pump(_frame);
    expect(f.value, greaterThan(1 - 150 / _phone.height));
    await t.pumpAndSettle();
    f.position(0);
  });

  testWidgets('pushing a new route cancels the old pull immediately', (
    t,
  ) async {
    final f = _Fixture(t);
    await f.open();
    final finger = await f.pull(150);
    f.position(150);
    final above = PageRouteBuilder<void>(
      opaque: false,
      pageBuilder: (_, _, _) => const SizedBox.expand(),
    );
    f.nav.currentState!.push(above);
    expect(f.route.pulling.value, isFalse);
    await t.pump();
    expect(f.route.pulling.value, isFalse);
    await t.pump(_frame);
    expect(f.value, greaterThan(1 - 150 / _phone.height));
    final before = f.value;
    await f.move(finger, 150);
    f.position((1 - before) * _phone.height);
    await finger.up();
    await t.pumpAndSettle();
    expect(above.isCurrent, isTrue);
    f.position(0);
  });

  for (final caught in [.3, .4]) {
    for (final dy in [-20.0, 20.0, distance + 10]) {
      testWidgets('caught opening at $caught then dragged $dy dp', (t) async {
        final f = _Fixture(t);
        await f.open(settle: false);
        final spring = SpringSimulation(KPanelFeel.openClose, 0, 1, 0);
        var micros = 0;
        while (spring.x(micros / 1e6) < caught) {
          micros++;
        }
        await t.pump(Duration(microseconds: micros));
        expect(f.value, closeTo(caught, .0001));
        final top = (1 - f.value) * _phone.height;
        final finger = await f.pull(dy, from: Offset(250, top + 160));
        f.position(top + dy);
        await t.pump(_frame);
        f.position(top + dy);
        await finger.up();
        if (dy > distance) {
          await f.gone();
        } else {
          await t.pumpAndSettle();
          f.position(0);
        }
      });
    }
  }

  testWidgets('a declared page skips nothing of its way after a slow frame', (
    t,
  ) async {
    const slow = Duration(milliseconds: 130);
    _size(t);
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(
      MaterialApp(navigatorKey: nav, home: const SizedBox.expand()),
    );
    final route = const KPullPage<void>(
      child: SizedBox.expand(key: _page),
    ).createRoute(nav.currentContext!) as KPullPageRoute<void>;
    nav.currentState!.push(route);
    await t.pump();
    await t.pump(slow);
    expect(route.animation!.value, inExclusiveRange(0, 0.1));
    await t.pumpAndSettle();
    expect(route.animation!.value, 1);

    nav.currentState!.pop();
    await t.pump();
    await t.pump(slow);
    expect(route.animation!.value, inExclusiveRange(0.9, 1));
    await t.pumpAndSettle();
    expect(find.byKey(_page), findsNothing);
  });

  testWidgets('resting content outside pull areas stays still', (t) async {
    final f = _Fixture(t);
    await f.open();
    final finger = await f.pull(120, from: const Offset(200, 300));
    f.position(0);
    expect(f.route.pulling.value, isFalse);
    await finger.up();
  });

  testWidgets('wavering at the top wakes the layer below only once', (t) async {
    final f = _Fixture(t);
    await f.open();
    expect(f.tickers.last, isFalse);
    f.tickers.clear();
    final finger = await f.pull(80);
    f.position(80);
    await f.move(finger, -80);
    f.position(0);
    expect(f.route.overlayEntries.first.opaque, isFalse);
    await f.move(finger, 80);
    f.position(80);
    expect(f.tickers, [true]);
    await finger.up();
    await t.pumpAndSettle();
    expect(f.tickers, [true, false]);
  });

  testWidgets('release at exactly one restores opacity and content taps', (
    t,
  ) async {
    final f = _Fixture(t);
    await f.open();
    final finger = await f.pull(60);
    await f.move(finger, -80);
    f.position(0);
    await finger.up();
    await t.pump();
    expect(f.route.overlayEntries.first.opaque, isTrue);
    await t.tap(find.byKey(_button));
    expect(f.taps, 1);
  });

  testWidgets('mouse pulls the header and leaves a list still', (t) async {
    final f = _Fixture(t);
    await f.open(list: true);
    final mouse = await f.pull(
      90,
      from: const Offset(200, 300),
      kind: PointerDeviceKind.mouse,
    );
    f.position(0);
    expect(f.scroll.offset, 0);
    await mouse.up();
    final header = await f.pull(90, kind: PointerDeviceKind.mouse);
    f.position(90);
    await header.up();
    await t.pumpAndSettle();
  });

  testWidgets('a moving page dims and rounds, blocking touches behind it', (
    t,
  ) async {
    final f = _Fixture(t);
    await f.open();
    expect(f.route.barrierDismissible, isFalse);
    expect(f.route.barrierColor, isNull);
    expect(f.route.barrierLabel, 'Page');
    final clip = find
        .ancestor(of: find.byKey(_page), matching: find.byType(ClipRRect))
        .first;
    expect(t.widget<ClipRRect>(clip).clipBehavior, Clip.none);
    final finger = await f.pull(22);
    f.position(22);
    expect(
      (t.widget<ClipRRect>(clip).borderRadius as BorderRadius).topLeft.x,
      closeTo(22, 1e-6),
    );
    await f.move(finger, 378);
    f.position(400);
    expect(
      t.widget<ClipRRect>(clip).borderRadius,
      const BorderRadius.vertical(
        top: Radius.circular(KPanelFeel.pageCornerMax),
      ),
    );
    expect(t.widget<ClipRRect>(clip).clipBehavior, Clip.antiAlias);
    expect(
      find.byWidgetPredicate(
        (w) =>
            w is ColoredBox &&
            w.color ==
                const Color(0xFF000000)
                    .withValues(alpha: KPanelFeel.pageDimMax * .5),
      ),
      findsOneWidget,
    );
    await t.tapAt(_header);
    expect(f.behindTaps, 0);
    await finger.up();
    await f.gone();
  });

  for (final adaptive in [true, false]) {
    testWidgets(
      'crossing 600 both ways at rest and mid-pull, adaptive $adaptive',
      (t) async {
        final f = _Fixture(t);
        await f.open(boxFromWidth: adaptive ? 600 : null, list: true);
        f.scroll.jumpTo(120);
        await t.pump();
        final body = t.element(find.byKey(_page));
        final position = f.scroll.position;
        Future<void> resize(Size size) async {
          t.view.physicalSize = size;
          await t.pump();
          expect(t.element(find.byKey(_page)), same(body));
          expect(f.scroll.position, same(position));
          expect(f.scroll.offset, 120);
        }

        for (final dragging in [false, true]) {
          final finger = dragging ? await f.pull(120) : null;
          if (dragging) f.position(120);
          await resize(_wide);
          expect(f.route.pulling.value, isFalse);
          if (adaptive) {
            f.position(0);
            expect(f.route.overlayEntries.first.opaque, isFalse);
            expect(find.byKey(_behind), findsOneWidget);
            expect(
              t
                  .widget<FadeTransition>(
                    find
                        .ancestor(
                          of: find.byKey(_page),
                          matching: find.byType(FadeTransition),
                        )
                        .first,
                  )
                  .opacity,
              isNot(same(kAlwaysCompleteAnimation)),
            );
          } else if (dragging) {
            await t.pump(_frame);
            expect(f.value, greaterThan(1 - 120 / _phone.height));
          }
          await t.pumpAndSettle();
          f.position(0);
          expect(f.route.overlayEntries.first.opaque, !adaptive);
          if (finger != null) {
            await f.move(finger, 80);
            f.position(0);
            await finger.up();
          }
          final fromWide = await f.pull(120);
          f.position(adaptive ? 0 : 120);
          if (!dragging) {
            await fromWide.cancel();
            await t.pumpAndSettle();
          }
          await resize(_phone);
          await t.pumpAndSettle();
          f.position(0);
          expect(f.route.overlayEntries.first.opaque, isTrue);
          if (dragging) {
            await f.move(fromWide, 90);
            f.position(0);
            await fromWide.up();
          }
        }
      },
    );
  }

  testWidgets('box fades without translation, ignores pulls and accepts taps', (
    t,
  ) async {
    final f = _Fixture(t);
    await f.open(boxFromWidth: 600, wide: true, settle: false);
    await t.pump(KMotion.dialogIn ~/ 2);
    expect(f.value, closeTo(.5, 1e-6));
    expect(t.getTopLeft(find.byKey(_page)).dy, 0);
    final fade = find
        .ancestor(of: find.byKey(_page), matching: find.byType(FadeTransition))
        .first;
    final opacity = t.widget<FadeTransition>(fade).opacity;
    expect(opacity.value, closeTo(KMotion.dialogCurve.transform(.5), 1e-6));
    await t.pump(_frame);
    expect(t.widget<FadeTransition>(fade).opacity, same(opacity));
    await t.tap(find.byKey(_button));
    expect(f.taps, 1);
    await t.pumpAndSettle();
    final finger = await f.pull(120);
    f.position(0);
    await finger.up();
    f.nav.currentState!.pop();
    await t.pump();
    await t.pump(KMotion.dialogIn ~/ 2);
    expect(f.value, closeTo(.5, 1e-6));
    expect(t.getTopLeft(find.byKey(_page)).dy, 0);
    await f.gone();
  });

  testWidgets('rotation springs back but keyboard insets keep the pull alive', (
    t,
  ) async {
    final f = _Fixture(t);
    await f.open();
    final finger = await f.pull(120);
    t.view.viewInsets = const FakeViewPadding(bottom: 240);
    addTearDown(t.view.resetViewInsets);
    await t.pump();
    f.position(120);
    await f.move(finger, 40);
    f.position(160);
    t.view.physicalSize = _phone.flipped;
    await t.pump();
    expect(f.route.pulling.value, isFalse);
    await t.pump(_frame);
    expect(f.value, greaterThan(.8));
    await t.pumpAndSettle();
    await f.move(finger, 100);
    f.position(0);
    await finger.up();
  });

  for (final pop in ['Back', 'release', 'result', 'box']) {
    testWidgets('crossing 600 after $pop finishes the pop', (t) async {
      final f = _Fixture(t);
      await f.open(boxFromWidth: 600, wide: pop == 'box');
      switch (pop) {
        case 'Back':
        case 'box':
          await t.binding.handlePopRoute();
        case 'release':
          final finger = await f.pull(150);
          await finger.up();
        case 'result':
          f.nav.currentState!.pop('selected');
      }
      await t.pump();
      await t.pump(const Duration(milliseconds: 50));
      expect(f.value, inExclusiveRange(0, 1));
      t.view.physicalSize = pop == 'box' ? _phone : _wide;
      await t.pump();
      expect(f.value, 0);
      await f.gone();
      expect(await f.result, pop == 'result' ? 'selected' : null);
    });
  }

  testWidgets('reduced motion follows the finger then jumps, including Back', (
    t,
  ) async {
    final f = _Fixture(t);
    await f.open(settle: false, reduced: true);
    f.position(0);
    final finger = await f.pull(60);
    f.position(60);
    await finger.up();
    await t.pump();
    f.position(0);
    await t.binding.handlePopRoute();
    await t.pump();
    expect(f.value, 0);
    await f.gone();
  });

  testWidgets('reduced motion enabled after push applies to a pull pop', (
    t,
  ) async {
    final f = _Fixture(t);
    await f.open();
    f.reduce.value = true;
    await t.pumpAndSettle();
    final finger = await f.pull(160);
    f.position(160);
    await finger.up();
    await t.pump();
    expect(f.value, 0);
    await f.gone();
  });

  testWidgets('a refused release returns to rest and can be pulled again', (
    t,
  ) async {
    final f = _Fixture(t);
    await f.open();
    var removed = false;
    f.route.addLocalHistoryEntry(
      LocalHistoryEntry(onRemove: () => removed = true),
    );
    final first = await f.pull(160);
    await first.up();
    await t.pumpAndSettle();
    expect(removed, isTrue);
    f.position(0);
    expect(f.route.overlayEntries.first.opaque, isTrue);
    final next = await f.pull(160);
    f.position(160);
    await next.up();
    await f.gone();
  });

  testWidgets('PopScope can refuse Back without breaking a pull', (t) async {
    final f = _Fixture(t);
    await f.open(canPop: false);
    final finger = await f.pull(80);
    await t.binding.handlePopRoute();
    await t.pump();
    f.position(80);
    await f.move(finger, 80);
    f.position(160);
    await finger.up();
    await f.gone();
  });

  testWidgets('only the next layer wakes and 30 moves leave content alone', (
    t,
  ) async {
    _size(t);
    final nav = GlobalKey<NavigatorState>();
    final lower = _CountingRoute();
    final top = _CountingRoute();
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        home: const SizedBox(key: _behind),
      ),
    );
    nav.currentState!.push(lower);
    await t.pumpAndSettle();
    nav.currentState!.push(top);
    await t.pumpAndSettle();
    expect(find.byKey(_behind), findsNothing);
    expect(find.byKey(lower.content), findsNothing);
    expect(find.byKey(top.content), findsOneWidget);

    final finger = await t.startGesture(_header);
    await finger.moveBy(Offset(0, _phone.height / 2));
    await t.pump();
    expect(top.animation!.value, .5);
    expect(find.byKey(_behind), findsNothing);
    expect(find.byKey(lower.content), findsOneWidget);
    expect(find.byKey(top.content), findsOneWidget);
    expect(
      KPullPageRoute.startPullOf(t.element(find.byKey(lower.content))),
      same(KPullDrag.dead),
    );
    final before = (lower.transitions, lower.work, top.work);
    final transitions = top.transitions;
    for (var i = 0; i < 30; ++i) {
      await finger.moveBy(const Offset(0, 2));
      await t.pump(_frame);
    }
    expect(top.transitions - transitions, 30);
    expect((lower.transitions, lower.work, top.work), before);
    expect(t.getTopLeft(find.byKey(top.content)).dy, closeTo(460, 1e-6));
    await finger.up();
    await t.pumpAndSettle();
    expect(find.byKey(lower.content), findsOneWidget);
    expect(find.byKey(top.content, skipOffstage: false), findsNothing);
    expect(find.byKey(_behind), findsNothing);
  });

  testWidgets('a same-key page updates its child and reports removal on pull', (
    t,
  ) async {
    _size(t);
    late StateSetter update;
    var text = 'before';
    Page<dynamic>? removed;
    await t.pumpWidget(
      MaterialApp(
        home: StatefulBuilder(
          builder: (_, setState) {
            update = setState;
            return Navigator(
              pages: [
                const MaterialPage<void>(child: SizedBox(key: _behind)),
                if (removed == null)
                  KPullPage<void>(
                    key: _page,
                    name: 'details',
                    child: Builder(
                      builder: (context) => KPullArea(
                        onStart: () => KPullPageRoute.startPullOf(context),
                        child: Text(text),
                      ),
                    ),
                  ),
              ],
              onDidRemovePage: (page) => setState(() => removed = page),
            );
          },
        ),
      ),
    );
    await t.pumpAndSettle();
    final route = ModalRoute.of(t.element(find.text('before')))!;
    update(() => text = 'after');
    await t.pumpAndSettle();
    expect(find.text('after'), findsOneWidget);
    expect(ModalRoute.of(t.element(find.text('after'))), same(route));
    final finger = await t.startGesture(_header);
    await finger.moveBy(const Offset(0, 160));
    await t.pump();
    expect(route.animation!.value, closeTo(.8, 1e-6));
    await finger.up();
    await t.pumpAndSettle();
    expect(removed, same(route.settings));
    expect(removed!.key, _page);
    expect(find.text('after', skipOffstage: false), findsNothing);
    expect(find.byKey(_behind), findsOneWidget);
  });

  testWidgets('first route cannot be pulled', (t) async {
    _size(t);
    late KPullDrag drag;
    final route = KPullPageRoute<void>(
      builder: (context) => KPullArea(
        onStart: () => drag = KPullPageRoute.startPullOf(context),
        child: const SizedBox.expand(key: _page),
      ),
    );
    await t.pumpWidget(MaterialApp(onGenerateRoute: (_) => route));
    await t.pumpAndSettle();
    expect(route.isFirst, isTrue);
    final finger = await t.startGesture(_header);
    await finger.moveBy(const Offset(0, 160));
    await t.pump();
    expect(drag, same(KPullDrag.dead));
    expect(route.animation!.value, 1);
    expect(t.getTopLeft(find.byKey(_page)).dy, 0);
    await finger.up();
  });
}

class _CountingRoute extends KPullPageRoute<void> {
  final content = UniqueKey();
  int transitions = 0;
  int builds = 0;
  int layouts = 0;
  int paints = 0;
  (int, int, int) get work => (builds, layouts, paints);

  @override
  Widget buildContent(BuildContext context) {
    builds++;
    return KPullArea(
      onStart: () => KPullPageRoute.startPullOf(context),
      child: _Probe(this),
    );
  }

  @override
  Widget buildTransitions(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    transitions++;
    return super.buildTransitions(
      context,
      animation,
      secondaryAnimation,
      child,
    );
  }
}

class _Probe extends LeafRenderObjectWidget {
  _Probe(this.route) : super(key: route.content);
  final _CountingRoute route;
  @override
  RenderObject createRenderObject(BuildContext context) => _RenderProbe(route);
}

class _RenderProbe extends RenderBox {
  _RenderProbe(this.route);
  final _CountingRoute route;

  @override
  void performLayout() {
    route.layouts++;
    size = constraints.biggest;
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    route.paints++;
    context.canvas.drawRect(offset & size, Paint());
  }
}
