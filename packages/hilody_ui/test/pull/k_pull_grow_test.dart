import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

const _page = ValueKey('page');
const _phone = Size(400, 800);
const _end = Rect.fromLTWH(328, 720, 56, 56);
const _start = Rect.fromLTWH(16, 720, 56, 56);
const _frame = Duration(milliseconds: 8);

class _Layouts extends SingleChildRenderObjectWidget {
  const _Layouts(this.count, {super.key, super.child});

  final List<Size> count;

  @override
  RenderObject createRenderObject(BuildContext context) => _Counting(count);
}

/// Counts how often what is inside the page is built anew.
class _Builds extends StatefulWidget {
  const _Builds(this.count, {required this.child});

  final List<Size> count;
  final Widget child;

  @override
  State<_Builds> createState() => _BuildsState();
}

class _BuildsState extends State<_Builds> {
  @override
  Widget build(BuildContext context) {
    widget.count.add(MediaQuery.sizeOf(context));
    return widget.child;
  }
}

class _Counting extends RenderProxyBox {
  _Counting(this.count);

  final List<Size> count;

  @override
  void performLayout() {
    super.performLayout();
    count.add(size);
  }
}

class _Fixture {
  _Fixture(this.t);

  final WidgetTester t;
  final nav = GlobalKey<NavigatorState>();
  final scroll = ScrollController();
  final layouts = <Size>[];
  final builds = <Size>[];
  late KPullPageRoute<void> route;

  Future<void> push({
    Rect place = _end,
    TextDirection direction = TextDirection.ltr,
  }) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = _phone;
    addTearDown(t.view.reset);
    addTearDown(scroll.dispose);
    await t.pumpWidget(
      MaterialApp(
        navigatorKey: nav,
        builder: (_, child) =>
            Directionality(textDirection: direction, child: child!),
        home: const SizedBox.expand(),
      ),
    );
    route = KPullPage<void>(
      growsFrom: (place: place, icon: const Icon(Icons.star)),
      child: _Layouts(
        layouts,
        key: _page,
        child: _Builds(
          builds,
          child: ListView(
            controller: scroll,
            children: const [SizedBox(height: 2000)],
          ),
        ),
      ),
    ).createRoute(nav.currentContext!) as KPullPageRoute<void>;
    nav.currentState!.push(route);
    await t.pump();
  }

  /// What is cut out of the screen: the outermost clip around the page.
  Rect get frame => t.getRect(
    find.ancestor(of: find.byKey(_page), matching: find.byType(ClipRRect)).last,
  );
}

void _expectNear(Rect actual, Rect expected, double within) {
  expect(actual.left, closeTo(expected.left, within));
  expect(actual.top, closeTo(expected.top, within));
  expect(actual.right, closeTo(expected.right, within));
  expect(actual.bottom, closeTo(expected.bottom, within));
}

void _accessibility(WidgetTester t, FakeAccessibilityFeatures features) {
  t.platformDispatcher.accessibilityFeaturesTestValue = features;
  addTearDown(t.platformDispatcher.clearAccessibilityFeaturesTestValue);
}

void main() {
  for (final (direction, place) in [
    (TextDirection.ltr, _end),
    (TextDirection.rtl, _start),
  ]) {
    testWidgets('grows from the place to the window, ${direction.name}', (
      t,
    ) async {
      final f = _Fixture(t);
      await f.push(place: place, direction: direction);
      _expectNear(f.frame, place, 1.1);
      var frames = 0;
      while (t.hasRunningAnimations) {
        await t.pump(_frame);
        final rect = f.frame;
        expect(rect.width, inInclusiveRange(place.width, _phone.width));
        expect(rect.height, inInclusiveRange(place.height, _phone.height));
        frames++;
      }
      expect(frames, greaterThan(20));
      _expectNear(f.frame, Offset.zero & _phone, 0.01);

      // Grown, it leaves like any other: it slides down, as wide as before.
      f.nav.currentState!.pop();
      await t.pump();
      await t.pump(const Duration(milliseconds: 100));
      final page = t.getRect(find.byKey(_page));
      expect(page.width, _phone.width);
      expect(page.top, greaterThan(0));
      await t.pumpAndSettle();
      expect(find.byKey(_page), findsNothing);
    });
  }

  testWidgets('a slow first frame skips nothing of the growth', (t) async {
    final f = _Fixture(t);
    await f.push();
    await t.pump(const Duration(milliseconds: 130));
    expect(f.frame.top, greaterThan(_end.top * 0.75));
    expect(f.frame.width, lessThan(56 + (400 - 56) / 4));
    await t.pumpAndSettle();
  });

  testWidgets('a pull is refused until the page is full', (t) async {
    final f = _Fixture(t);
    await f.push();
    final context = t.element(find.byKey(_page));
    await t.pump(const Duration(milliseconds: 100));
    expect(KPullPageRoute.startPullOf(context).alive, isFalse);
    expect(t.hasRunningAnimations, isTrue);
    await t.pumpAndSettle();
    final drag = KPullPageRoute.startPullOf(context);
    expect(drag.alive, isTrue);
    drag.cancel();
    await t.pumpAndSettle();
  });

  testWidgets('left while it grows, the shape goes down as it is', (t) async {
    final f = _Fixture(t);
    await f.push();
    while (f.frame.top > _end.top * 2 / 3) {
      await t.pump(_frame);
    }
    final before = f.frame;
    f.nav.currentState!.pop();
    await t.pump();
    _expectNear(f.frame, before, 1);
    var last = before;
    while (t.hasRunningAnimations) {
      await t.pump(_frame);
      if (find.byKey(_page).evaluate().isEmpty) break;
      final rect = f.frame;
      expect(rect.top, greaterThanOrEqualTo(last.top));
      expect(rect.width, closeTo(before.width, 0.01));
      expect(rect.height, closeTo(before.height, 0.01));
      last = rect;
    }
    expect(last.top, greaterThan(_phone.height - 20));
    await t.pumpAndSettle();
    expect(find.byKey(_page), findsNothing);
  });

  testWidgets('open and at rest, it follows the window', (t) async {
    final f = _Fixture(t);
    await f.push();
    await t.pumpAndSettle();
    t.view.physicalSize = const Size(800, 400);
    await t.pumpAndSettle();
    expect(f.frame, Offset.zero & const Size(800, 400));
    expect(t.getRect(find.byKey(_page)), Offset.zero & const Size(800, 400));
  });

  testWidgets('with a screen reader it slides', (t) async {
    _accessibility(
      t,
      const FakeAccessibilityFeatures(accessibleNavigation: true),
    );
    final f = _Fixture(t);
    await f.push();
    while (t.hasRunningAnimations) {
      expect(f.frame.width, _phone.width);
      await t.pump(_frame);
    }
    expect(f.frame, Offset.zero & _phone);
  });

  testWidgets('with animations off it is there at once', (t) async {
    _accessibility(t, const FakeAccessibilityFeatures(disableAnimations: true));
    final f = _Fixture(t);
    await f.push();
    await t.pump(_frame);
    expect(f.frame, Offset.zero & _phone);
    expect(t.hasRunningAnimations, isFalse);
  });

  testWidgets('the page keeps its state and is built and laid out once', (
    t,
  ) async {
    final f = _Fixture(t);
    await f.push();
    final state = t.state(find.byType(Scrollable));
    f.scroll.jumpTo(300);
    await t.pumpAndSettle();
    expect(t.state(find.byType(Scrollable)), same(state));
    expect(f.scroll.offset, 300);
    expect(f.layouts, [_phone]);
    expect(f.builds, [_phone]);
  });
}
