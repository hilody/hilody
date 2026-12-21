import 'dart:math' as math;

import 'package:flutter/gestures.dart';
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
        final two = size != _wide && scale == 1;
        final low = two ? h * .6 : full;

        testWidgets('2.1 fits short lists without scrolling or gaps', (
          t,
        ) async {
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
          expect(find.semantics.byAction(SemanticsAction.expand), findsNothing);
        });
        testWidgets('2.2 2.4 first frame through entry, header and footer', (
          t,
        ) async {
          await _open(t, _body(), size: size, scale: scale, settle: false);
          for (var i = 0; i < 22; i++) {
            expect(_height(t), closeTo(low, .01));
            expect(
              t.getTopLeft(find.byKey(_header)).dy,
              closeTo(_top(t) + 24, .01),
            );
            expect(
              t.getBottomLeft(find.byKey(_footer)).dy,
              closeTo(_top(t) + low - 8, .01),
            );
            await t.pump(const Duration(milliseconds: 16));
          }
        });
        testWidgets('2.2 2.3 each delta crosses list, stops and route', (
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
          final g = await _grab(t, find.text('row 1'));
          Future<void> check(double dy, double top, double offset) async {
            await _move(t, g, dy);
            expect(_top(t), closeTo(top, .01));
            expect(c.offset, closeTo(offset, .01));
            expect(
              t.getBottomLeft(find.byKey(_footer)).dy,
              closeTo(_top(t) + _height(t) - 8, .01),
            );
          }

          final start = _height(t);
          await check(-(full - start + 6), 56, c.offset + 6);
          await check(c.offset + 14, 70, 0);
          await check(full - low + 11, h - low + 25, 0);
          await check(-35, two ? h - low - 10 : 56, two ? 0 : 10);
          await _release(t, g);
          expect(_height(t), closeTo(low, .01));
        }, variant: _both);

        testWidgets(
          '2.5 keyboard restores both stops and exposes focused field',
          (t) async {
            await _open(t, _body(input: true), size: size, scale: scale);
            for (final stop in [low, if (two) full]) {
              if (stop != low) {
                await t.flingFrom(
                  t.getCenter(_grip),
                  const Offset(0, -100),
                  1600,
                );
                await t.pumpAndSettle();
              }
              expect(_height(t), closeTo(stop, .01));
              await t.showKeyboard(find.byType(TextField));
              t.view.viewInsets = FakeViewPadding(bottom: h * .35);
              await t.pumpAndSettle();
              expect(_height(t), closeTo(full, .01));
              expect(
                t.getBottomLeft(find.byType(TextField)).dy,
                closeTo(h * .65 - 8, .01),
              );
              t.view.resetViewInsets();
              await t.pumpAndSettle();
              expect(_height(t), closeTo(stop, .01));
            }
          },
          variant: _both,
        );

        testWidgets('2.6 resize retains scroll offset and stop', (t) async {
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
            expect(
              _height(t),
              closeTo(
                next == _wide || scale == 2
                    ? next.height - 56
                    : next.height * .6,
                .01,
              ),
            );
            expect(c.offset, 180);
          }
        });
        testWidgets('2.7 filter to three rows and clear', (t) async {
          final count = ValueNotifier(60);
          addTearDown(count.dispose);
          await _open(
            t,
            ValueListenableBuilder(
              valueListenable: count,
              builder: (_, n, _) => _body(count: n),
            ),
            size: size,
            scale: scale,
          );
          count.value = 3;
          await t.pumpAndSettle();
          expect(_height(t), 256);
          count.value = 60;
          await t.pumpAndSettle();
          expect(_height(t), closeTo(low, .01));
        });
        testWidgets('2.8 fixed still drags without stops', (t) async {
          await _open(t, _body(), size: size, scale: scale, fixed: true);
          expect(_height(t), closeTo(h * .8, .01));
          final g = await _grab(t, find.text('row 1'), dy: 20);
          final start = _top(t);
          await _move(t, g, 45);
          expect(_top(t), closeTo(start + 45, .01));
          await _release(t, g);
          expect(_height(t), closeTo(h * .8, .01));
        }, variant: _both);

        testWidgets('2.9 stacked long child leaves 24 and one scrim', (
          t,
        ) async {
          await _open(t, _rows(), size: size, scale: scale);
          showKSheet<void>(
            t.element(_grip),
            stacked: true,
            builder: (_) => _body(),
          ).ignore();
          await t.pumpAndSettle();
          for (final stop in [low, if (two) full]) {
            if (stop != low) {
              await t.flingFrom(
                t.getCenter(_grip.last),
                const Offset(0, -100),
                1600,
              );
              await t.pumpAndSettle();
            }
            expect(_height(t), closeTo(stop, .01));
            expect(_top(t) - t.getTopLeft(_sheet.first).dy, closeTo(24, .01));
            expect(
              t
                  .widgetList<ModalBarrier>(find.byType(ModalBarrier))
                  .where((b) => (b.color?.a ?? 0) > .01),
              hasLength(1),
            );
          }
        }, variant: _both);

        testWidgets('2.10 grip actions follow the stop', (t) async {
          await _open(t, _body(), size: size, scale: scale);
          SemanticsNode grip() => t.getSemantics(_grip);
          expect(
            grip().getSemanticsData().hasAction(SemanticsAction.expand),
            two,
          );
          if (two) {
            for (final action in [
              SemanticsAction.expand,
              SemanticsAction.collapse,
            ]) {
              expect(grip().getSemanticsData().hasAction(action), isTrue);
              t.binding.renderViews.first.owner!.semanticsOwner!.performAction(
                grip().id,
                action,
              );
              await t.pumpAndSettle();
              expect(
                _height(t),
                closeTo(action == SemanticsAction.expand ? full : low, .01),
              );
            }
          }
          expect(
            grip().getSemanticsData().hasAction(SemanticsAction.tap),
            isTrue,
          );
        });
      });
    }
  }
  for (final size in [_phone, _small]) {
    final full = size.height - 56;
    final low = size.height * .6;
    for (final fast in [true, false]) {
      testWidgets('2.3 $size full past low never closes fast=$fast', (t) async {
        await _open(t, _body(), size: size);
        await t.fling(find.text('row 2'), const Offset(0, -100), 1600);
        await t.pumpAndSettle();
        expect(_height(t), closeTo(full, .01));
        if (fast) {
          await t.fling(find.text('row 2'), Offset(0, full - low + 100), 2200);
          await t.pumpAndSettle();
        } else {
          final g = await _grab(t, find.text('row 1'), dy: 20);
          await _move(t, g, _height(t) - low + low * .6);
          expect(_top(t), closeTo(size.height - low * .4, .01));
          await _release(t, g);
        }
        expect(_top(t), closeTo(size.height - low, .01));
        await t.fling(find.text('row 1'), const Offset(0, 120), 1500);
        await t.pumpAndSettle();
        expect(_sheet, findsNothing);
      }, variant: _both);
    }
    testWidgets(
      '2.2 $size flick between stops suppresses ballistic only there',
      (t) async {
        final c = ScrollController();
        addTearDown(c.dispose);
        var builds = 0;
        await _open(
          t,
          Builder(
            builder: (_) {
              builds++;
              return _body(controller: c);
            },
          ),
          size: size,
        );
        final before = builds;
        await t.fling(find.text('row 1'), const Offset(0, -80), 1500);
        await t.pumpAndSettle();
        expect(_height(t), closeTo(full, .01));
        expect(c.offset, 0);
        expect(builds, before);
        await t.fling(find.text('row 2'), const Offset(0, -80), 1500);
        final released = c.offset;
        await t.pumpAndSettle();
        expect(c.offset, greaterThan(released + 50));
        t.view.physicalSize = _wide;
        await t.pumpAndSettle();
        t.view.physicalSize = size;
        await t.pumpAndSettle();
        expect(_height(t), closeTo(full, .01));
      },
      variant: _both,
    );
  }
  testWidgets('2.1 exactly 85 percent still fits', (t) async {
    await _open(t, SizedBox(height: 873 * .85 - 32));
    expect(_height(t), closeTo(873 * .85, .01));
  });
  for (final initial in [300.0, 600.0]) {
    testWidgets('2.7 arriving while held at $initial waits then grows', (
      t,
    ) async {
      final loaded = ValueNotifier(false);
      addTearDown(loaded.dispose);
      await _open(
        t,
        ValueListenableBuilder(
          valueListenable: loaded,
          builder: (_, ready, _) => ready ? _body() : SizedBox(height: initial),
        ),
      );
      final g = await _grab(t, _grip, dy: 20);
      await _move(t, g, 36);
      final held = _top(t);
      loaded.value = true;
      await t.pumpAndSettle();
      expect(_top(t), closeTo(held, .01));
      await _release(t, g);
      expect(_height(t), closeTo(initial < 500 ? 873 * .6 : 817, .01));
    }, variant: _both);
  }
  testWidgets('2.3 another list ending cannot release a held list', (t) async {
    await _open(
      t,
      Row(
        children: [
          Expanded(child: _rows()),
          Expanded(child: _rows()),
        ],
      ),
    );
    final first = await _grab(t, find.text('row 2').first);
    await _move(t, first, -70);
    final held = _top(t);
    final other = await _grab(t, find.text('row 2').last);
    await _move(t, other, -30);
    await _release(t, other);
    expect(_top(t), closeTo(held, .01));
    await _release(t, first);
    expect(_height(t), closeTo(873 * .6, .01));
  }, variant: _both);

  testWidgets('2.2 wheel, focus and semantics do not expand', (t) async {
    final c = ScrollController();
    addTearDown(c.dispose);
    await _open(t, _body(controller: c));
    final mouse = TestPointer(7, PointerDeviceKind.mouse);
    mouse.hover(t.getCenter(find.text('row 1')));
    await t.sendEventToBinding(mouse.scroll(const Offset(0, 80)));
    await t.pumpAndSettle();
    expect(c.offset, 80);
    await Scrollable.ensureVisible(t.element(find.text('row 9')), alignment: 0);
    await t.pumpAndSettle();
    expect(c.offset, greaterThan(80));
    t.semantics.scrollUp();
    await t.pumpAndSettle();
    expect(_height(t), closeTo(873 * .6, .01));
  }, variant: _both);
  for (final busy in [true, false]) {
    testWidgets('2.4 locked full busy=$busy', (t) async {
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
      final g = await _grab(t, find.text('row 2'));
      final before = c.offset;
      await _move(t, g, -40);
      expect(c.offset, closeTo(before + 40, .01));
      await _move(t, g, 120);
      expect(c.offset, 0);
      expect(_top(t), 56);
      await _release(t, g);
    }, variant: _both);
  }
  testWidgets('turning busy keeps the stop; mid drag it goes to the nearest', (
    t,
  ) async {
    final busy = ValueNotifier(false);
    addTearDown(busy.dispose);
    await _open(t, _body(), busy: busy);
    const low = 873 * .6;
    for (final value in [true, false]) {
      busy.value = value;
      for (var i = 0; i < 10; i++) {
        await t.pump(const Duration(milliseconds: 16));
        expect(_height(t), closeTo(low, .01));
      }
    }
    final g = await _grab(t, _grip);
    await _move(t, g, -200);
    final held = _height(t);
    expect(held, greaterThan(low + 150));
    busy.value = true;
    await t.pump();
    await t.pump();
    await t.pump(const Duration(milliseconds: 16));
    // Springs from where the finger left it, no jump.
    expect(_height(t), closeTo(held, 40));
    await t.pumpAndSettle();
    expect(_height(t), closeTo(817, .01));
    busy.value = false;
    await _release(t, g);
    expect(_height(t), closeTo(817, .01));
  }, variant: _both);

  testWidgets('opened busy at the full stop stays there afterwards', (t) async {
    final busy = ValueNotifier(true);
    addTearDown(busy.dispose);
    await _open(t, _body(), busy: busy);
    expect(_height(t), 817);
    busy.value = false;
    await t.pumpAndSettle();
    expect(_height(t), 817);
  });

  testWidgets('2.5 rises with the keyboard, no jump', (t) async {
    await _open(t, _body(input: true));
    var last = _height(t);
    for (final inset in [30.0, 90.0, 180.0, 260.0, 300.0, 200.0, 80.0, 0.0]) {
      t.view.viewInsets = FakeViewPadding(bottom: inset);
      await t.pump();
      expect(_height(t), closeTo(math.min(873 * .6 + inset, 817), .01));
      expect(
        t.getBottomLeft(find.byType(TextField)).dy,
        closeTo(873 - inset - 8, .01),
      );
      last = _height(t);
    }
    expect(last, closeTo(873 * .6, .01));
  });

  testWidgets('2.1 long, short, then medium content fits again', (t) async {
    final count = ValueNotifier(60);
    addTearDown(count.dispose);
    await _open(
      t,
      ValueListenableBuilder(
        valueListenable: count,
        builder: (_, n, _) => _body(count: n),
      ),
    );
    for (final (n, height) in [(3, 256.0), (11, 640.0), (60, 817.0)]) {
      count.value = n;
      await t.pumpAndSettle();
      expect(_height(t), closeTo(height, .01));
    }
  });

  testWidgets('2.3 reduced motion nearest stop in one frame', (t) async {
    await _open(t, _body(), reduce: true);
    final g = await _grab(t, _grip);
    await _move(t, g, -180);
    await g.up();
    await t.pump();
    expect(_height(t), 817);
  }, variant: _both);

  testWidgets('2.3 collapse starts at the natural edge below full', (t) async {
    await _open(t, const SizedBox(height: 730));
    await t.flingFrom(t.getCenter(_grip), const Offset(0, -90), 1600);
    await t.pumpAndSettle();
    expect(_height(t), 762);
    final g = await _grab(t, _grip, dy: 20);
    final before = _top(t);
    await _move(t, g, 30);
    expect(_top(t), closeTo(before + 30, .01));
    await _release(t, g);
    expect(_height(t), 762);
  }, variant: _both);

  testWidgets('2.9 a stricter stacked ceiling also suppresses low', (t) async {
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
    expect(
      t
          .getSemantics(_grip)
          .getSemanticsData()
          .hasAction(SemanticsAction.expand),
      isFalse,
    );
  });

  group('review 5c-3', () {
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

    testWidgets('a list that stops scrolling at its natural edge still turns '
        'back', (t) async {
      final c = ScrollController();
      addTearDown(c.dispose);
      await _open(t, _body(count: 14, controller: c));
      final g = await _grab(t, find.text('row 5'));
      final start = _height(t);
      await _move(t, g, start - 784);
      expect(_height(t), closeTo(784, .01));
      await _move(t, g, -30);
      await _move(t, g, 90);
      expect(_height(t), closeTo(694, .01));
      await _move(t, g, 110);
      expect(_height(t), closeTo(584, .01));
      await _release(t, g);
      expect(_height(t), closeTo(873 * .6, .01));
    }, variant: _both);

    for (final distance in [80.0, 100.0, 120.0]) {
      testWidgets(
        'full: a flick down $distance collapses from the upper half',
        (t) async {
          await _open(t, _body());
          for (final on in [find.text('row 1'), _grip]) {
            await t.fling(on, const Offset(0, -80), 1500);
            await t.pumpAndSettle();
            expect(_height(t), closeTo(817, .01));
            await t.fling(on, Offset(0, distance), 1500);
            await t.pumpAndSettle();
            expect(_height(t), closeTo(873 * .6, .01));
          }
        },
        variant: _both,
      );
    }

    testWidgets('long to medium content fits, also when scrolled', (t) async {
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
      c.jumpTo(300);
      await t.pump();
      count.value = 11;
      await t.pumpAndSettle();
      expect(_height(t), closeTo(640, .01));
      expect(c.position.maxScrollExtent, 0);
      count.value = 40;
      await t.pumpAndSettle();
      c.jumpTo(700);
      count.value = 39;
      await t.pumpAndSettle();
      expect(c.offset, 700);
    });

    testWidgets('medium content fits again after turning the phone', (t) async {
      await _open(t, _body(count: 7), size: _small);
      final height = _height(t);
      expect(height, 448);
      for (final size in [_wide, _small]) {
        t.view.physicalSize = size;
        await t.pumpAndSettle();
      }
      expect(_height(t), height);
    });

    testWidgets('keyboard during a pull: no third stop afterwards', (t) async {
      for (final on in [find.text('row 1'), _grip]) {
        await _open(t, _body(input: true));
        final g = await _grab(t, on);
        await _move(t, g, -100);
        await t.showKeyboard(find.byType(TextField));
        t.view.viewInsets = const FakeViewPadding(bottom: 310);
        await t.pumpAndSettle();
        await _release(t, g);
        t.view.resetViewInsets();
        await t.pumpAndSettle();
        expect(_height(t), closeTo(873 * .6, .01));
        Navigator.of(t.element(_grip)).pop();
        await t.pumpAndSettle();
      }
    });

    testWidgets('content shrinking under the finger waits for the release', (
      t,
    ) async {
      final count = ValueNotifier(60);
      addTearDown(count.dispose);
      for (final (list, rows) in [(true, 3), (false, 3), (true, 11)]) {
        count.value = 60;
        await _open(
          t,
          ValueListenableBuilder(
            valueListenable: count,
            builder: (_, n, _) => _body(count: n),
          ),
        );
        final g = await _grab(t, list ? find.text('row 1') : _grip);
        await _move(t, g, -100);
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
      count.value = 11;
      await t.pumpAndSettle();
      expect(_height(t), closeTo(873 * .6, .01));
      await g.up();
      await t.pumpAndSettle();
      expect(_height(t), 640);
    });

    testWidgets('a screen reader scroll with a finger resting on the grip', (
      t,
    ) async {
      for (final down in [true, false]) {
        final c = ScrollController(initialScrollOffset: down ? 30 : 0);
        addTearDown(c.dispose);
        await _open(t, _body(controller: c));
        final top = _top(t);
        final g = await t.startGesture(t.getCenter(_grip));
        down ? t.semantics.scrollDown() : t.semantics.scrollUp();
        await t.pumpAndSettle();
        expect(_sheet, findsOneWidget);
        expect(_top(t), closeTo(top, .01));
        expect(c.offset, down ? 0 : greaterThan(200));
        await g.up();
        await t.pumpAndSettle();
        Navigator.of(t.element(_grip)).pop();
        await t.pumpAndSettle();
      }
    }, variant: _both);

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
