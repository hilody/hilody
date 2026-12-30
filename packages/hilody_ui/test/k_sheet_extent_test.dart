import 'dart:math' as math;

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/k_modal_surface.dart';
import 'package:hilody_ui/src/widgets/k_sheet_grip.dart';
import 'package:hilody_ui/src/widgets/k_sheet_stack.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';
import 'support/scaled_host.dart';

const _both = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});
const _phone = Size(393, 873);
const _wide = Size(873, 393);
const _small = Size(360, 640);
const _header = Key('head');
const _footer = Key('foot');
final _sheet = find.byType(BottomSheet);
final _grip = find.byType(KSheetGrip);

Widget _rows({ScrollController? controller, int count = 60}) =>
    ListView.builder(
      controller: controller,
      shrinkWrap: true,
      itemCount: count,
      itemExtent: 48,
      itemBuilder: (_, i) => Text('row $i'),
    );

Widget _body({
  ScrollController? controller,
  int count = 60,
  bool input = false,
}) => Column(
  mainAxisSize: MainAxisSize.min,
  children: [
    const SizedBox(key: _header, height: 32),
    Flexible(
      child: _rows(controller: controller, count: count),
    ),
    SizedBox(key: _footer, height: 48, child: input ? const TextField() : null),
  ],
);

Future<void> _open(
  WidgetTester t,
  Widget child, {
  Size size = _phone,
  double scale = 1,
  bool fixed = false,
  bool keepHeight = false,
  bool reduce = false,
  bool draggable = true,
  ValueNotifier<bool>? busy,
  bool settle = true,
}) async {
  useWindow(t, size);
  t.view.padding = const FakeViewPadding(top: 24);
  t.view.viewPadding = const FakeViewPadding(top: 24);
  await t.pumpWidget(
    scaledHost(const SizedBox(), textScale: scale, reduceMotion: reduce),
  );
  showKSheet<void>(
    t.element(find.byType(Scaffold)),
    builder: (_) => child,
    fixedHeight: fixed,
    keepHeight: keepHeight,
    maxHeightFraction: fixed ? .8 : .5,
    draggable: draggable,
    busy: busy,
  ).ignore();
  await t.pump();
  if (settle) await t.pumpAndSettle();
}

double _height(WidgetTester t) => t.getSize(_sheet.last).height;
double _top(WidgetTester t) => t.getTopLeft(_sheet.last).dy;
Future<TestGesture> _grab(WidgetTester t, Finder on, {double dy = -20}) async {
  final g = await t.startGesture(t.getCenter(on));
  await g.moveBy(Offset(0, dy));
  await t.pump();
  return g;
}

Future<void> _move(WidgetTester t, TestGesture g, double dy) async {
  await g.moveBy(Offset(0, dy));
  await t.pump();
}

Future<void> _release(WidgetTester t, TestGesture g) async {
  await g.moveBy(Offset.zero, timeStamp: const Duration(seconds: 4));
  await g.up(timeStamp: const Duration(seconds: 5));
  await t.pumpAndSettle();
}

void main() {
  for (final size in [_phone, _wide, _small]) {
    for (final scale in [1.0, 2.0]) {
      group('$size x$scale', () {
        final h = size.height;
        final full = h - 56;
        // 75 % of the window, or the full height when 75 % is too low.
        final limit = h * .75 >= 24 + 304 * scale ? h * .75 : full;

        testWidgets('short content is as tall as its rows', (t) async {
          final c = ScrollController();
          addTearDown(c.dispose);
          await _open(
            t,
            _body(count: 3, controller: c),
            size: size,
            scale: scale,
          );
          expect(_height(t), 256);
          expect(c.position.maxScrollExtent, 0);
        });
        testWidgets('long content opens at the limit and scrolls to the end', (
          t,
        ) async {
          final c = ScrollController();
          addTearDown(c.dispose);
          await _open(
            t,
            _body(controller: c),
            size: size,
            scale: scale,
            settle: false,
          );
          for (var i = 0; i < 22; i++) {
            expect(_height(t), closeTo(limit, .01));
            expect(
              t.getTopLeft(find.byKey(_header)).dy,
              closeTo(_top(t) + 24, .01),
            );
            expect(
              t.getBottomLeft(find.byKey(_footer)).dy,
              closeTo(_top(t) + limit - 8, .01),
            );
            await t.pump(const Duration(milliseconds: 16));
          }
          await t.pumpAndSettle();
          // Pulling up never makes the sheet taller, it only scrolls.
          await t.fling(find.text('row 1'), const Offset(0, -200), 2000);
          await t.pumpAndSettle();
          expect(_height(t), closeTo(limit, .01));
          c.jumpTo(c.position.maxScrollExtent);
          await t.pumpAndSettle();
          expect(
            t.getBottomLeft(find.text('row 59')).dy,
            lessThanOrEqualTo(t.getTopLeft(find.byKey(_footer)).dy),
          );
        }, variant: _both);
        testWidgets('a list hands the rest of a pull to the route', (t) async {
          final c = ScrollController(initialScrollOffset: 20);
          addTearDown(c.dispose);
          await _open(
            t,
            _body(controller: c),
            size: size,
            scale: scale,
          );
          final g = await _grab(t, find.text('row 2'), dy: 20);
          final top = _top(t);
          await _move(t, g, 30);
          expect(c.offset, 0);
          final moved = _top(t);
          expect(moved, greaterThan(top));
          await _move(t, g, -10);
          expect(_top(t), closeTo(moved - 10, .01));
          await _release(t, g);
          expect(_height(t), closeTo(limit, .01));
          expect(_top(t), closeTo(h - limit, .01));
        }, variant: _both);
        testWidgets('the keyboard lifts the sheet up to the full height', (
          t,
        ) async {
          await _open(t, _body(input: true), size: size, scale: scale);
          await t.showKeyboard(find.byType(TextField));
          t.view.viewInsets = FakeViewPadding(bottom: h * .35);
          await t.pumpAndSettle();
          expect(_height(t), closeTo(math.min(limit + h * .35, full), .01));
          expect(
            t.getBottomLeft(find.byType(TextField)).dy,
            closeTo(h * .65 - 8, .01),
          );
          t.view.resetViewInsets();
          await t.pumpAndSettle();
          expect(_height(t), closeTo(limit, .01));
        }, variant: _both);
        testWidgets('resize keeps the scroll offset and follows the limit', (
          t,
        ) async {
          final c = ScrollController();
          addTearDown(c.dispose);
          await _open(
            t,
            _body(controller: c),
            size: size,
            scale: scale,
          );
          c.jumpTo(180);
          for (final next in [_wide, _phone, size]) {
            t.view.physicalSize = next;
            await t.pumpAndSettle();
            final share = next.height * .75;
            expect(
              _height(t),
              closeTo(
                share >= 24 + 304 * scale ? share : next.height - 56,
                .01,
              ),
            );
            expect(c.offset, 180);
          }
        });
        testWidgets('a fixed sheet keeps its height and still drags', (
          t,
        ) async {
          await _open(t, _body(), size: size, scale: scale, fixed: true);
          expect(_height(t), closeTo(h * .8, .01));
          final g = await _grab(t, find.text('row 1'), dy: 20);
          final start = _top(t);
          await _move(t, g, 45);
          expect(_top(t), closeTo(start + 45, .01));
          await _release(t, g);
          expect(_height(t), closeTo(h * .8, .01));
        }, variant: _both);
        testWidgets('a stacked long child leaves 24 and one scrim', (t) async {
          await _open(t, _rows(), size: size, scale: scale);
          showKSheet<void>(
            t.element(_grip),
            stacked: true,
            builder: (_) => _body(),
          ).ignore();
          await t.pumpAndSettle();
          expect(_height(t), closeTo(limit, .01));
          // The receding parent shows a 24 dp strip above the child.
          expect(_top(t) - t.getTopLeft(_sheet.first).dy, closeTo(24, .01));
          expect(
            t
                .widgetList<ModalBarrier>(find.byType(ModalBarrier))
                .where((b) => (b.color?.a ?? 0) > .01),
            hasLength(1),
          );
        }, variant: _both);
        testWidgets('pulling the long list down closes the sheet', (t) async {
          await _open(t, _body(), size: size, scale: scale);
          await t.fling(find.text('row 1'), const Offset(0, 120), 1500);
          await t.pumpAndSettle();
          expect(_sheet, findsNothing);
        }, variant: _both);
        testWidgets('the grip offers dismiss only', (t) async {
          await _open(t, _body(), size: size, scale: scale);
          final data = t.getSemantics(_grip).getSemanticsData();
          expect(data.hasAction(SemanticsAction.tap), isTrue);
          expect(data.hasAction(SemanticsAction.expand), isFalse);
          expect(data.hasAction(SemanticsAction.collapse), isFalse);
        });
      });
    }
  }

  // Content between the old 60 % and the limit is shown whole.
  for (final height in [873 * .65, 873 * .75]) {
    testWidgets('content of $height dp is shown whole', (t) async {
      await _open(t, SizedBox(height: height - 32));
      expect(_height(t), closeTo(height, .01));
    });
  }
  testWidgets('content just past the limit is cut to it', (t) async {
    await _open(t, const SizedBox(height: 873 * .75));
    expect(_height(t), closeTo(873 * .75, .01));
  });

  testWidgets('long, short, then medium content fits again', (t) async {
    final count = ValueNotifier(60);
    addTearDown(count.dispose);
    await _open(
      t,
      ValueListenableBuilder(
        valueListenable: count,
        builder: (_, n, _) => _body(count: n),
      ),
    );
    for (final (n, height) in [(3, 256.0), (8, 496.0), (60, 873 * .75)]) {
      count.value = n;
      await t.pumpAndSettle();
      expect(_height(t), closeTo(height, .01));
    }
  });

  testWidgets('a screen reader scrolls while a finger rests on the grip', (
    t,
  ) async {
    final c = ScrollController(initialScrollOffset: 30);
    addTearDown(c.dispose);
    await _open(t, _body(controller: c));
    final top = _top(t);
    final finger = await t.startGesture(t.getCenter(_grip));
    t.semantics.scrollDown();
    await t.pumpAndSettle();
    expect(c.offset, 0);
    expect(_top(t), closeTo(top, .01));
    t.semantics.scrollUp();
    await t.pumpAndSettle();
    expect(c.offset, greaterThan(200));
    expect(_top(t), closeTo(top, .01));
    await _release(t, finger);
    expect(_top(t), closeTo(top, .01));
  }, variant: _both);

  for (final grip in [true, false]) {
    testWidgets('keyboard opens during a downward pull, grip=$grip', (t) async {
      await _open(t, _body(input: true));
      final top = _top(t);
      final g = await _grab(t, grip ? _grip : find.text('row 1'), dy: 20);
      await _move(t, g, 60);
      expect(_top(t), greaterThan(top));
      await t.showKeyboard(find.byType(TextField));
      t.view.viewInsets = const FakeViewPadding(bottom: 310);
      await t.pumpAndSettle();
      expect(_height(t), closeTo(_phone.height - 24 - 32, .01));
      await _release(t, g);
      expect(
        t.getBottomLeft(find.byType(TextField)).dy,
        closeTo(_phone.height - 310 - 8, .01),
      );
      t.view.resetViewInsets();
      await t.pumpAndSettle();
      expect(_height(t), closeTo(_phone.height * .75, .01));
      expect(_top(t), closeTo(top, .01));
    }, variant: _both);
  }

  testWidgets(
    'removing a row preserves scroll and shorter content fits after rotation',
    (t) async {
      final count = ValueNotifier(40);
      final c = ScrollController();
      addTearDown(count.dispose);
      addTearDown(c.dispose);
      await _open(
        t,
        ValueListenableBuilder(
          valueListenable: count,
          builder: (_, n, _) => _body(count: n, controller: c),
        ),
      );
      c.jumpTo(700);
      await t.pump();
      count.value--;
      await t.pumpAndSettle();
      expect(c.offset, 700);
      expect(_height(t), closeTo(_phone.height * .75, .01));
      count.value = 8;
      const fitted = 24 + 32 + 8 * 48 + 48 + 8;
      for (final size in [_phone, _wide, _phone]) {
        t.view.physicalSize = size;
        await t.pumpAndSettle();
        expect(_height(t), size == _wide ? _wide.height - 24 - 32 : fitted);
        expect(c.offset, 0);
      }
    },
  );

  testWidgets('another list ending cannot release a held list', (t) async {
    await _open(
      t,
      Row(
        children: [
          Expanded(child: _rows()),
          Expanded(child: _rows()),
        ],
      ),
    );
    final first = await _grab(t, find.text('row 2').first, dy: 20);
    await _move(t, first, 70);
    final held = _top(t);
    final other = await _grab(t, find.text('row 2').last, dy: 20);
    await _move(t, other, 30);
    await _release(t, other);
    expect(_top(t), closeTo(held, .01));
    await _release(t, first);
    expect(_height(t), closeTo(873 * .75, .01));
  }, variant: _both);

  for (final busy in [true, false]) {
    testWidgets('a locked long sheet stays at the limit busy=$busy', (t) async {
      final lock = ValueNotifier(busy);
      addTearDown(lock.dispose);
      final c = ScrollController();
      addTearDown(c.dispose);
      await _open(
        t,
        _body(controller: c),
        busy: lock,
        draggable: busy,
      );
      expect(_height(t), closeTo(873 * .75, .01));
      final g = await _grab(t, find.text('row 2'));
      final before = c.offset;
      await _move(t, g, -40);
      expect(c.offset, closeTo(before + 40, .01));
      await _move(t, g, 120);
      expect(c.offset, 0);
      expect(_top(t), closeTo(873 * .25, .01));
      await _release(t, g);
    }, variant: _both);
  }

  testWidgets('rises with the keyboard, no jump', (t) async {
    await _open(t, _body(input: true));
    for (final inset in [30.0, 90.0, 180.0, 260.0, 300.0, 200.0, 80.0, 0.0]) {
      t.view.viewInsets = FakeViewPadding(bottom: inset);
      await t.pump();
      expect(_height(t), closeTo(math.min(873 * .75 + inset, 817), .01));
      expect(
        t.getBottomLeft(find.byType(TextField)).dy,
        closeTo(873 - inset - 8, .01),
      );
    }
  });

  testWidgets('a stricter stacked ceiling wins over the limit', (t) async {
    useWindow(t, _phone);
    await t.pumpWidget(
      scaledHost(
        KStackedSheetScope(
          maxStackedHeight: 490,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Builder(
              builder: (context) => kBuildBottomSheetContent(
                context,
                builder: (_) => _body(),
                fixedHeight: false,
                draggable: true,
                bottomGap: 8,
                keyboardAware: false,
              ),
            ),
          ),
        ),
      ),
    );
    await t.pumpAndSettle();
    expect(t.getTopLeft(_grip).dy, 383);
  });

  group('held content', () {
    testWidgets('busy in the frame of the release: stays', (t) async {
      final busy = ValueNotifier(false);
      addTearDown(busy.dispose);
      await _open(t, _body(), busy: busy);
      final top = _top(t);
      final g = await _grab(t, find.text('row 1'), dy: 20);
      await _move(t, g, 300);
      busy.value = true;
      await g.up();
      await t.pumpAndSettle();
      expect(_sheet, findsOneWidget);
      expect(_top(t), closeTo(top, .01));
    }, variant: _both);

    testWidgets('content shrinking under the finger waits for the release', (
      t,
    ) async {
      final count = ValueNotifier(60);
      addTearDown(count.dispose);
      for (final (list, rows) in [(true, 3), (false, 3), (true, 8)]) {
        count.value = 60;
        await _open(
          t,
          ValueListenableBuilder(
            valueListenable: count,
            builder: (_, n, _) => _body(count: n),
          ),
        );
        final g = await _grab(t, list ? find.text('row 1') : _grip, dy: 20);
        await _move(t, g, 30);
        final held = _top(t);
        count.value = rows;
        await t.pumpAndSettle();
        expect(_top(t), closeTo(held, .01));
        await _release(t, g);
        expect(_height(t), 112 + rows * 48);
        Navigator.of(t.element(_grip)).pop();
        await t.pumpAndSettle();
      }
    }, variant: _both);

    testWidgets('content shrinking under a resting finger fits on release', (
      t,
    ) async {
      final count = ValueNotifier(60);
      addTearDown(count.dispose);
      await _open(
        t,
        ValueListenableBuilder(
          valueListenable: count,
          builder: (_, n, _) => _body(count: n),
        ),
      );
      final g = await t.startGesture(t.getCenter(_grip));
      count.value = 8;
      await t.pumpAndSettle();
      expect(_height(t), closeTo(873 * .75, .01));
      await g.up();
      await t.pumpAndSettle();
      expect(_height(t), 496);
    });

    testWidgets('a cancelled pointer never closes', (t) async {
      for (final on in [find.text('row 1'), _grip]) {
        await _open(t, _body());
        final top = _top(t);
        final g = await _grab(t, on, dy: 20);
        await _move(t, g, 290);
        await g.cancel();
        await t.pumpAndSettle();
        expect(_sheet, findsOneWidget);
        expect(_top(t), closeTo(top, .01));
        Navigator.of(t.element(_grip)).pop();
        await t.pumpAndSettle();
      }
    }, variant: _both);
  });

  for (final keep in [true, false]) {
    testWidgets('3 shorter then taller pages, resize, keepHeight=$keep', (
      t,
    ) async {
      final page = ValueNotifier(400.0);
      addTearDown(page.dispose);
      await _open(
        t,
        ValueListenableBuilder(
          valueListenable: page,
          builder: (_, height, _) => Column(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              SizedBox(key: _header, height: height),
              const SizedBox(key: _footer, height: 40),
            ],
          ),
        ),
        keepHeight: keep,
      );
      Future<void> check(double height, double expected) async {
        page.value = height;
        await t.pumpAndSettle();
        expect(_height(t), expected + 72);
        expect(t.getTopLeft(find.byKey(_header)).dy, _top(t) + 24);
        expect(
          t.getBottomLeft(find.byKey(_footer)).dy,
          t.view.physicalSize.height - 8,
        );
      }

      await check(400, 400);
      await check(120, keep ? 400 : 120);
      await check(450, 450);
      await check(100, keep ? 450 : 100);
      t.view.physicalSize = _small;
      await check(100, 100);
    });
  }
}
