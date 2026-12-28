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

  /// How often the page was asked where to shrink into.
  var asked = 0;

  Future<void> push({
    Rect? place = _end,
    bool asks = true,
    bool between = false,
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
    if (between) {
      nav.currentState!.push(
        MaterialPageRoute<void>(builder: (_) => const SizedBox.expand()),
      );
      await t.pumpAndSettle();
    }
    await open(place: place, asks: asks);
  }

  /// Puts the page up again, over what is there.
  Future<void> open({Rect? place = _end, bool asks = true}) async {
    nav.currentState!.push(
      KPullPage<void>(
        shrinksTo: !asks
            ? null
            : () {
                asked++;
                return place == null
                    ? null
                    : (place: place, icon: const Icon(Icons.star));
              },
        child: _Layouts(
          layouts,
          key: _page,
          child: Builder(
            builder: (context) {
              builds.add(MediaQuery.sizeOf(context));
              return ListView(
                controller: scroll,
                children: const [SizedBox(height: 2000)],
              );
            },
          ),
        ),
      ).createRoute(nav.currentContext!),
    );
    await t.pumpAndSettle();
  }

  bool get there => find.byKey(_page).evaluate().isNotEmpty;

  /// What is cut out of the screen: the outermost clip around the page.
  Rect get frame => t.getRect(
    find.ancestor(of: find.byKey(_page), matching: find.byType(ClipRRect)).last,
  );

  KPullDrag pull(double dp) {
    final drag = KPullPageRoute.startPullOf(t.element(find.byKey(_page)));
    drag.update(-dp);
    return drag;
  }

  Future<void> pop() async {
    nav.currentState!.pop();
    await t.pump();
  }

  /// The frames of the way out from the one on screen to the last with a page.
  Future<List<Rect>> way() async {
    final frames = [frame];
    for (var i = 0; i < 200; i++) {
      await t.pump(_frame);
      if (!there) return frames;
      frames.add(frame);
    }
    fail('the page did not leave');
  }
}

List<double> _off(Rect rect, Rect place) => [
  (rect.left - place.left).abs(),
  (rect.top - place.top).abs(),
  (rect.right - place.right).abs(),
  (rect.bottom - place.bottom).abs(),
];

/// Never wider and never further from [place], and in it at the end.
void _expectShrinks(List<Rect> frames, Rect place, {double within = 1.1}) {
  expect(frames.length, greaterThan(20));
  for (var i = 1; i < frames.length; i++) {
    expect(frames[i].width, lessThanOrEqualTo(frames[i - 1].width + 0.01));
    final before = _off(frames[i - 1], place);
    final now = _off(frames[i], place);
    for (var side = 0; side < 4; side++) {
      expect(now[side], lessThanOrEqualTo(before[side] + 0.01));
    }
  }
  expect(_off(frames.last, place), everyElement(lessThanOrEqualTo(within)));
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
    testWidgets('slid up, then popped, it shrinks into the place, '
        '${direction.name}', (t) async {
      final f = _Fixture(t);
      await f.push(place: place, direction: direction);
      await f.pop();
      expect(f.frame, Offset.zero & _phone);
      _expectShrinks(await f.way(), place);
      expect(f.asked, 1);
    });
  }

  testWidgets('pulled and let go, it shrinks from where it is, the content '
      'where it was', (t) async {
    t.view.padding = const FakeViewPadding(top: 24);
    final f = _Fixture(t);
    await f.push();
    final drag = f.pull(300);
    await t.pump();
    final before = t.getRect(find.byKey(_page));
    expect(before.top, 300);
    drag.end(0);
    await t.pump();
    expect(f.frame, before);
    expect(t.getRect(find.byKey(_page)), before);
    await t.pumpAndSettle();
    expect(f.there, isFalse);
  });

  testWidgets('pulled far down, its last frame is in the place', (t) async {
    final f = _Fixture(t);
    await f.push();
    final drag = f.pull(500);
    await t.pump();
    drag.end(0);
    await t.pump();
    final frames = await f.way();
    expect(_off(frames.last, _end), everyElement(lessThanOrEqualTo(1.5)));
  });

  testWidgets('it leaves the finger with the finger\'s speed', (t) async {
    final f = _Fixture(t);
    await f.push();
    Future<double> travel(double speed) async {
      final drag = f.pull(500);
      await t.pump();
      drag.end(speed);
      await t.pump();
      await t.pump(const Duration(milliseconds: 16));
      final moved = f.frame.top - 500;
      await t.pumpAndSettle();
      return moved;
    }

    final still = await travel(0);
    await f.open();
    expect(await travel(-1000) - still, greaterThan(10));
  });

  testWidgets('a slow first frame skips nothing of the way', (t) async {
    final f = _Fixture(t);
    await f.push();
    await f.pop();
    await t.pump(const Duration(milliseconds: 130));
    expect(f.frame.left, lessThan(_end.left / 4));
    await t.pumpAndSettle();
  });

  for (final (name, asks, place, between, reader, asked) in [
    ('no place to ask for', false, _end, false, false, 0),
    ('no place in the answer', true, null, false, false, 1),
    ('a route in between', true, _end, true, false, 0),
    ('a screen reader', true, _end, false, true, 0),
  ]) {
    testWidgets('it slides down with $name', (t) async {
      if (reader) {
        _accessibility(
          t,
          const FakeAccessibilityFeatures(accessibleNavigation: true),
        );
      }
      final f = _Fixture(t);
      await f.push(asks: asks, place: place, between: between);
      await f.pop();
      final frames = await f.way();
      expect(frames.map((r) => r.width), everyElement(_phone.width));
      expect(f.asked, asked);
    });
  }

  testWidgets('with animations off it is gone at once', (t) async {
    _accessibility(t, const FakeAccessibilityFeatures(disableAnimations: true));
    final f = _Fixture(t);
    await f.push();
    await f.pop();
    await t.pump(_frame);
    expect(f.there, isFalse);
    expect(f.asked, 0);
  });

  testWidgets('a window resized on the way ends it at once', (t) async {
    final f = _Fixture(t);
    await f.push();
    await f.pop();
    await t.pump(const Duration(milliseconds: 50));
    expect(f.there, isTrue);
    t.view.physicalSize = const Size(800, 400);
    await t.pump();
    expect(f.there, isFalse);
  });

  testWidgets('pulled, sprung back and shrunk, the page is built and laid out '
      'once and keeps its offset', (t) async {
    final f = _Fixture(t);
    await f.push();
    f.scroll.jumpTo(300);
    final drag = f.pull(50);
    await t.pump();
    drag.end(0);
    await t.pumpAndSettle();
    await f.pop();
    await t.pump(const Duration(milliseconds: 100));
    expect(f.frame.width, lessThan(_phone.width));
    expect(f.scroll.offset, 300);
    expect(f.layouts, [_phone]);
    expect(f.builds, [_phone]);
    await t.pumpAndSettle();
  });
}
