import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/k_modal_surface.dart';
import 'package:hilody_ui/src/widgets/k_sheet_grip.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

const _both = TargetPlatformVariant({
  TargetPlatform.android,
  TargetPlatform.iOS,
});

/// Past the touch slop (18), so the drag is accepted on this move.
const double _slop = 20;

int _pops = 0;

class _PopCounter extends NavigatorObserver {
  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) => _pops++;
}

late BuildContext _host;

Future<void> _pumpHost(WidgetTester tester, {bool reduceMotion = false}) async {
  useWindow(tester, const Size(400, 800));
  _pops = 0;
  await tester.pumpWidget(
    MaterialApp(
      theme: buildHilodyTheme(brightness: Brightness.light),
      navigatorObservers: [_PopCounter()],
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) {
            _host = context;
            return const SizedBox.expand();
          },
        ),
      ),
    ),
  );
}

Future<void> _open(
  WidgetTester tester,
  Widget body, {
  bool draggable = true,
  bool reduceMotion = false,
  ValueNotifier<bool>? busy,
}) async {
  await _pumpHost(tester, reduceMotion: reduceMotion);
  kShowBottomSheet<void>(
    _host,
    maxHeightFraction: .85,
    draggable: draggable,
    busy: busy,
    builder: (_) => body,
  ).ignore();
  await tester.pumpAndSettle();
}

Widget _rows({
  ScrollController? controller,
  ScrollPhysics? physics,
  bool reverse = false,
  bool shrinkWrap = false,
  int count = 40,
  String name = 'row',
}) => ListView.builder(
  controller: controller,
  physics: physics,
  reverse: reverse,
  shrinkWrap: shrinkWrap,
  itemCount: count,
  itemExtent: 48,
  itemBuilder: (_, i) => Text('$name $i'),
);

double _top(WidgetTester tester) =>
    tester.getTopLeft(find.byType(BottomSheet).last).dy;

/// Puts a finger on [finder] and moves it past the drag slop, so that every
/// later delta counts in full. The slop travels sideways-free, [up] or down.
Future<TestGesture> _grab(
  WidgetTester tester,
  Finder finder, {
  bool up = false,
}) async {
  final gesture = await tester.startGesture(tester.getCenter(finder));
  await gesture.moveBy(Offset(0, up ? -_slop : _slop));
  await tester.pump();
  return gesture;
}

Future<void> _move(WidgetTester tester, TestGesture gesture, double dy) async {
  await gesture.moveBy(Offset(0, dy));
  await tester.pump();
}

/// Lets go with no speed: the finger rests first.
Future<void> _restAndUp(WidgetTester tester, TestGesture gesture) async {
  await gesture.moveBy(Offset.zero, timeStamp: const Duration(seconds: 5));
  await gesture.up(timeStamp: const Duration(seconds: 6));
}

void main() {
  group('plain body', () {
    testWidgets('guard springs back and asks once before closing', (
      tester,
    ) async {
      final answer = Completer<bool>();
      var asks = 0;
      await _open(
        tester,
        KSheetDiscardGuard(
          needed: true,
          ask: () {
            asks++;
            return answer.future;
          },
          child: const SizedBox(height: 360, child: Text('guarded body')),
        ),
      );
      final top = _top(tester);
      final gesture = await _grab(tester, find.text('guarded body'));
      await _move(tester, gesture, 300);
      await _restAndUp(tester, gesture);
      await tester.pump();
      expect(asks, 1);
      expect(_pops, 0);
      await tester.pumpAndSettle();
      expect(_top(tester), closeTo(top, .5));
      final second = await _grab(tester, find.text('guarded body'));
      await _move(tester, second, 300);
      await _restAndUp(tester, second);
      await tester.pump();
      expect(asks, 1);
      answer.complete(true);
      await tester.pumpAndSettle();
      expect(_pops, 1);
    }, variant: _both);

    group('discard guard', () {
      late List<Completer<bool>> asked;
      setUp(() => asked = []);
      Widget guard({required bool needed, Widget? child}) => KSheetDiscardGuard(
        needed: needed,
        ask: () {
          final answer = Completer<bool>();
          asked.add(answer);
          return answer.future;
        },
        child:
            child ?? const SizedBox(height: 360, child: Text('guarded body')),
      );
      final body = find.text('guarded body');

      testWidgets('not needed: closes at once', (tester) async {
        await _open(tester, guard(needed: false));
        await tester.fling(body, const Offset(0, 120), 1500);
        await tester.pumpAndSettle();
        expect(asked, isEmpty);
        expect(_pops, 1);
      }, variant: _both);

      testWidgets('flick: keep stays and can ask again, drop closes once', (
        tester,
      ) async {
        await _open(tester, guard(needed: true));
        final top = _top(tester);
        await tester.fling(body, const Offset(0, 120), 1500);
        await tester.pumpAndSettle();
        asked.single.complete(false);
        await tester.pumpAndSettle();
        expect(_pops, 0);
        expect(_top(tester), closeTo(top, .5));

        await tester.fling(body, const Offset(0, 120), 1500);
        await tester.pumpAndSettle();
        expect(asked, hasLength(2));
        asked.last.complete(true);
        await tester.pumpAndSettle();
        expect(_pops, 1);
        expect(find.byType(BottomSheet), findsNothing);
      }, variant: _both);

      testWidgets('grip and a list at its top ask too', (tester) async {
        await _open(tester, guard(needed: true, child: _rows()));
        await tester.fling(find.text('row 3'), const Offset(0, 120), 1500);
        await tester.pumpAndSettle();
        expect(asked, hasLength(1));
        asked.last.complete(false);
        await tester.pumpAndSettle();
        await tester.fling(find.byType(KSheetGrip), const Offset(0, 120), 1500);
        await tester.pumpAndSettle();
        expect(asked, hasLength(2));
        expect(_pops, 0);
      }, variant: _both);

      testWidgets('Back and the scrim do not ask', (tester) async {
        for (final close in <Future<void> Function()>[
          () => tester.binding.handlePopRoute(),
          () => tester.tapAt(const Offset(200, 40)),
        ]) {
          await _open(tester, guard(needed: true));
          await close();
          await tester.pumpAndSettle();
          expect(asked, isEmpty);
          expect(_pops, 1);
        }
      });

      testWidgets('a yes while saving or under another route pops nothing', (
        tester,
      ) async {
        final busy = ValueNotifier(false);
        addTearDown(busy.dispose);
        await _open(tester, guard(needed: true), busy: busy);
        await tester.fling(body, const Offset(0, 120), 1500);
        await tester.pumpAndSettle();
        busy.value = true;
        asked.last.complete(true);
        await tester.pumpAndSettle();
        expect(_pops, 0);

        busy.value = false;
        await tester.pumpAndSettle();
        await tester.fling(body, const Offset(0, 120), 1500);
        await tester.pumpAndSettle();
        showDialog<void>(
          context: _host,
          builder: (_) => const AlertDialog(title: Text('cover')),
        ).ignore();
        await tester.pumpAndSettle();
        asked.last.complete(true);
        await tester.pumpAndSettle();
        expect(_pops, 0);
        expect(find.text('cover'), findsOneWidget);
      });

      testWidgets('the sheet leaving under the question pops nothing more', (
        tester,
      ) async {
        await _open(tester, guard(needed: true));
        await tester.fling(body, const Offset(0, 120), 1500);
        await tester.pumpAndSettle();
        Navigator.of(_host).pop();
        await tester.pumpAndSettle();
        asked.single.complete(true);
        await tester.pumpAndSettle();
        expect(_pops, 1);
        expect(tester.takeException(), isNull);
      });
    });

    testWidgets('follows the finger 1:1 both ways and springs back', (
      tester,
    ) async {
      await _open(tester, const SizedBox(height: 360, child: Text('body')));
      final top = _top(tester);
      final gesture = await _grab(tester, find.text('body'));
      final start = _top(tester);
      await _move(tester, gesture, 30);
      expect(_top(tester) - start, closeTo(30, .5));
      await _move(tester, gesture, 25);
      expect(_top(tester) - start, closeTo(55, .5));
      await _move(tester, gesture, -40);
      expect(_top(tester) - start, closeTo(15, .5));
      await _move(tester, gesture, -200);
      expect(_top(tester), closeTo(top, .5));
      await _move(tester, gesture, 20);
      await _restAndUp(tester, gesture);
      await tester.pumpAndSettle();
      expect(_top(tester), closeTo(top, .5));
      expect(_pops, 0);
    }, variant: _both);

    testWidgets('a finger catches the sheet while it springs back', (
      tester,
    ) async {
      await _open(tester, const SizedBox(height: 360, child: Text('body')));
      final top = _top(tester);
      var gesture = await _grab(tester, find.text('body'));
      await _move(tester, gesture, 120);
      await _restAndUp(tester, gesture);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      gesture = await _grab(tester, find.text('body'));
      final caught = _top(tester);
      await _move(tester, gesture, 10);
      final held = _top(tester);
      expect(held, greaterThan(top));
      expect(held, greaterThanOrEqualTo(caught - 60));
      await tester.pump(const Duration(milliseconds: 300));
      expect(_top(tester), closeTo(held, .5));
      await _move(tester, gesture, 10);
      expect(_top(tester) - held, closeTo(10, .5));
      await _restAndUp(tester, gesture);
      await tester.pumpAndSettle();
      expect(_top(tester), closeTo(top, .5));
    });

    testWidgets('no drag action for screen readers', (tester) async {
      final handle = tester.ensureSemantics();
      await _open(tester, const SizedBox(height: 360, child: Text('body')));
      expect(find.semantics.byAction(SemanticsAction.scrollDown), findsNothing);
      expect(find.semantics.byAction(SemanticsAction.scrollUp), findsNothing);
      handle.dispose();
    });
  });

  group('list body', () {
    for (final (name, physics) in <(String, ScrollPhysics?)>[
      ('default', null),
      ('always scrollable', const AlwaysScrollableScrollPhysics()),
      ('clamping', const ClampingScrollPhysics()),
    ]) {
      testWidgets('at its top drags the sheet and goes back ($name)', (
        tester,
      ) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await _open(
          tester,
          SizedBox(
            height: 440,
            child: _rows(controller: controller, physics: physics),
          ),
        );
        final top = _top(tester);
        final gap = tester.getTopLeft(find.text('row 0')).dy - top;
        final gesture = await _grab(tester, find.text('row 5'));
        final start = _top(tester);
        await _move(tester, gesture, 30);
        expect(_top(tester) - start, closeTo(30, .5));
        expect(
          tester.getTopLeft(find.text('row 0')).dy - _top(tester),
          closeTo(gap, .5),
        );
        // Back up: the sheet returns first, then the list scrolls.
        final shift = _top(tester) - top;
        await _move(tester, gesture, -(shift + 25));
        expect(_top(tester), closeTo(top, .5));
        expect(controller.offset, closeTo(25, .5));
        await _restAndUp(tester, gesture);
        await tester.pumpAndSettle();
        expect(_pops, 0);
      }, variant: _both);
    }

    testWidgets('released below the threshold springs back to its place', (
      tester,
    ) async {
      await _open(tester, _rows());
      final top = _top(tester);
      final gesture = await _grab(tester, find.text('row 5'));
      await _move(tester, gesture, 90);
      expect(_top(tester) - top, greaterThan(80));
      await _restAndUp(tester, gesture);
      await tester.pumpAndSettle();
      expect(_top(tester), closeTo(top, .5));
      expect(_pops, 0);
    }, variant: _both);

    testWidgets('mid list: 20 dp with 6 dp left moves the sheet 14 dp', (
      tester,
    ) async {
      final controller = ScrollController(initialScrollOffset: 300);
      addTearDown(controller.dispose);
      await _open(tester, _rows(controller: controller));
      final top = _top(tester);
      final gesture = await _grab(tester, find.text('row 8'));
      await _move(tester, gesture, controller.offset - 6);
      expect(controller.offset, closeTo(6, .01));
      expect(_top(tester), closeTo(top, .01));
      await _move(tester, gesture, 20);
      expect(controller.offset, 0);
      expect(_top(tester) - top, closeTo(14, .5));
      await _restAndUp(tester, gesture);
      await tester.pumpAndSettle();
    }, variant: _both);

    testWidgets('a flick after the sheet is back still flings the list', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await _open(
        tester,
        SizedBox(height: 440, child: _rows(controller: controller)),
      );
      final gesture = await _grab(tester, find.text('row 8'));
      await _move(tester, gesture, 30);
      var time = const Duration(milliseconds: 100);
      for (var i = 0; i < 8; i++) {
        time += const Duration(milliseconds: 8);
        await gesture.moveBy(const Offset(0, -25), timeStamp: time);
      }
      await gesture.up(timeStamp: time);
      final released = controller.offset;
      await tester.pumpAndSettle();
      expect(controller.offset, greaterThan(released + 50));
      expect(_pops, 0);
    });

    testWidgets('a flick up with the sheet still down only brings it back', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await _open(tester, _rows(controller: controller));
      final top = _top(tester);
      final gesture = await _grab(tester, find.text('row 5'));
      await _move(tester, gesture, 150);
      var time = const Duration(milliseconds: 100);
      for (var i = 0; i < 4; i++) {
        time += const Duration(milliseconds: 8);
        await gesture.moveBy(const Offset(0, -20), timeStamp: time);
      }
      await gesture.up(timeStamp: time);
      await tester.pumpAndSettle();
      expect(_top(tester), closeTo(top, .5));
      expect(controller.offset, 0);
      expect(_pops, 0);
    }, variant: _both);

    testWidgets('a list shorter than the sheet drags it', (tester) async {
      await _open(tester, SizedBox(height: 400, child: _rows(count: 3)));
      final gesture = await _grab(tester, find.text('row 1'));
      final start = _top(tester);
      await _move(tester, gesture, 30);
      expect(_top(tester) - start, closeTo(30, .5));
      await _restAndUp(tester, gesture);
      await tester.pumpAndSettle();
      expect(_pops, 0);
    }, variant: _both);

    testWidgets('a reversed list drags the sheet from its own top edge', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await _open(tester, _rows(controller: controller, reverse: true));
      final top = _top(tester);
      final gesture = await _grab(tester, find.text('row 5'));
      await _move(tester, gesture, 100);
      // Newest at the bottom: a pull down shows older rows, the sheet stays.
      expect(controller.offset, greaterThan(90));
      expect(_top(tester), closeTo(top, .01));
      final max = controller.position.maxScrollExtent;
      controller.jumpTo(max);
      await gesture.up();
      await tester.pumpAndSettle();
      controller.jumpTo(max - 6);
      await tester.pump();
      final again = await _grab(tester, find.text('row 33'), up: true);
      final left = max - controller.offset;
      await _move(tester, again, left + 14);
      expect(controller.offset, closeTo(max, .01));
      expect(_top(tester) - top, closeTo(14, .5));
      await _restAndUp(tester, again);
      await tester.pumpAndSettle();
    }, variant: _both);

    testWidgets('replaced under the finger does not leave the sheet stuck', (
      tester,
    ) async {
      final loaded = ValueNotifier(false);
      addTearDown(loaded.dispose);
      await _open(
        tester,
        SizedBox(
          height: 400,
          child: ValueListenableBuilder(
            valueListenable: loaded,
            builder: (_, value, _) => value ? const Text('loaded') : _rows(),
          ),
        ),
      );
      final top = _top(tester);
      final gesture = await _grab(tester, find.text('row 4'));
      await _move(tester, gesture, 60);
      loaded.value = true;
      await tester.pump();
      expect(_top(tester), greaterThan(top + 50));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_top(tester), closeTo(top, .5));
      expect(_pops, 0);
    });
  });

  group('release', () {
    // A fast pull ends at 1000 dp/s, a slow one rests before the finger lifts.
    Future<void> pull(
      WidgetTester tester,
      String on,
      double distance, {
      required bool fast,
    }) async {
      final top = _top(tester);
      if (fast) {
        // One steady pull: the slop first, as a finger does it.
        final gesture = await tester.startGesture(
          tester.getCenter(find.text(on)),
        );
        var time = Duration.zero;
        for (final step in [_slop, for (var i = 0; i < 5; i++) distance / 5]) {
          time += Duration(microseconds: (step * 1000).round());
          await gesture.moveBy(Offset(0, step), timeStamp: time);
        }
        await tester.pump();
        expect(_top(tester) - top, closeTo(distance, .5));
        await gesture.up(timeStamp: time);
      } else {
        final gesture = await _grab(tester, find.text(on), up: true);
        // The grab went up: nothing moved yet, all of the distance counts.
        expect(_top(tester), closeTo(top, .01));
        await _move(tester, gesture, distance);
        expect(_top(tester) - top, closeTo(distance, .5));
        await _restAndUp(tester, gesture);
      }
      await tester.pumpAndSettle();
    }

    const body = SizedBox(height: 360, child: Text('body'));
    const on = 'body';
    testWidgets('fast: 11 dp stays, 13 dp closes once', (tester) async {
      await _open(tester, body);
      await pull(tester, on, 11, fast: true);
      expect(_pops, 0);
      await pull(tester, on, 13, fast: true);
      expect(_pops, 1);
      expect(find.byType(BottomSheet), findsNothing);
    }, variant: _both);

    testWidgets('slow: 49 % stays, 51 % closes once', (tester) async {
      await _open(tester, body);
      final height = tester.getSize(find.byType(BottomSheet)).height;
      await pull(tester, on, height * .49, fast: false);
      expect(_pops, 0);
      await pull(tester, on, height * .51, fast: false);
      expect(_pops, 1);
      expect(find.byType(BottomSheet), findsNothing);
    }, variant: _both);

    testWidgets('a list pulled past half closes once', (tester) async {
      await _open(tester, SizedBox(height: 360, child: _rows()));
      final gesture = await _grab(tester, find.text('row 1'));
      await _move(tester, gesture, 260);
      await _restAndUp(tester, gesture);
      await tester.pumpAndSettle();
      expect(_pops, 1);
      expect(find.byType(BottomSheet), findsNothing);
    }, variant: _both);

    testWidgets('a list flicked down from its top closes once', (tester) async {
      await _open(tester, _rows());
      await tester.fling(find.text('row 3'), const Offset(0, 120), 1500);
      await tester.pumpAndSettle();
      expect(_pops, 1);
      expect(find.byType(BottomSheet), findsNothing);
    }, variant: _both);

    testWidgets('closes a body that uses Back for its own levels', (
      tester,
    ) async {
      var levels = 0;
      await _open(
        tester,
        PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) levels++;
          },
          child: const SizedBox(height: 360, child: Text('body')),
        ),
      );
      final gesture = await _grab(tester, find.text('body'));
      await _move(tester, gesture, 280);
      await _restAndUp(tester, gesture);
      await tester.pumpAndSettle();
      expect(find.byType(BottomSheet), findsNothing);
      expect(levels, 0);
    });

    testWidgets('popped under the finger still leaves', (tester) async {
      await _open(tester, const SizedBox(height: 360, child: Text('body')));
      final gesture = await _grab(tester, find.text('body'));
      await _move(tester, gesture, 60);
      Navigator.of(_host).pop();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_pops, 1);
      expect(find.byType(BottomSheet), findsNothing);
    });

    testWidgets('reduced motion: back in one frame', (tester) async {
      await _open(
        tester,
        const SizedBox(height: 360, child: Text('body')),
        reduceMotion: true,
      );
      final top = _top(tester);
      final gesture = await _grab(tester, find.text('body'));
      await _move(tester, gesture, 60);
      expect(_top(tester), greaterThan(top + 50));
      await _restAndUp(tester, gesture);
      await tester.pump();
      expect(_top(tester), closeTo(top, .5));
    });
  });

  group('the sheet stays', () {
    testWidgets('when a fling reaches the top of the list', (tester) async {
      final controller = ScrollController(initialScrollOffset: 400);
      addTearDown(controller.dispose);
      await _open(tester, _rows(controller: controller));
      final top = _top(tester);
      await tester.fling(find.text('row 10'), const Offset(0, 100), 4000);
      for (var i = 0; i < 60; i++) {
        await tester.pump(const Duration(milliseconds: 16));
        expect(_top(tester), closeTo(top, .01));
      }
      await tester.pumpAndSettle();
      expect(controller.offset, 0);
      expect(_pops, 0);
    }, variant: _both);

    testWidgets('on the mouse wheel and a jump to a row', (tester) async {
      final controller = ScrollController(initialScrollOffset: 30);
      addTearDown(controller.dispose);
      await _open(
        tester,
        SizedBox(height: 440, child: _rows(controller: controller)),
      );
      final top = _top(tester);
      final mouse = TestPointer(1, PointerDeviceKind.mouse);
      mouse.hover(tester.getCenter(find.text('row 5')));
      await tester.sendEventToBinding(mouse.scroll(const Offset(0, -200)));
      await tester.pump();
      expect(controller.offset, 0);
      expect(_top(tester), closeTo(top, .01));
      Scrollable.ensureVisible(
        tester.element(find.text('row 9')),
        duration: const Duration(milliseconds: 100),
        alignment: 1,
      ).ignore();
      await tester.pumpAndSettle();
      expect(_top(tester), closeTo(top, .01));
    });

    testWidgets('while busy, and the list still scrolls', (tester) async {
      final busy = ValueNotifier(true);
      final controller = ScrollController(initialScrollOffset: 100);
      addTearDown(busy.dispose);
      addTearDown(controller.dispose);
      await _open(tester, _rows(controller: controller), busy: busy);
      final top = _top(tester);
      final gesture = await _grab(tester, find.text('row 5'));
      await _move(tester, gesture, 60);
      expect(controller.offset, lessThan(60));
      await _move(tester, gesture, 300);
      expect(controller.offset, 0);
      expect(_top(tester), closeTo(top, .01));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_pops, 0);
    }, variant: _both);

    testWidgets('when it turns busy under the finger: it springs back', (
      tester,
    ) async {
      final busy = ValueNotifier(false);
      addTearDown(busy.dispose);
      await _open(
        tester,
        const SizedBox(height: 360, child: Text('body')),
        busy: busy,
      );
      final top = _top(tester);
      final gesture = await _grab(tester, find.text('body'));
      await _move(tester, gesture, 280);
      busy.value = true;
      await tester.pumpAndSettle();
      expect(_top(tester), closeTo(top, .5));
      await _move(tester, gesture, 30);
      expect(_top(tester), closeTo(top, .5));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_pops, 0);
    });

    testWidgets('when not draggable', (tester) async {
      await _open(tester, _rows(), draggable: false);
      final top = _top(tester);
      var gesture = await _grab(tester, find.text('row 2'));
      await _move(tester, gesture, 200);
      expect(_top(tester), closeTo(top, .01));
      await gesture.up();
      gesture = await _grab(tester, find.byType(KSheetGrip));
      await _move(tester, gesture, 200);
      expect(_top(tester), closeTo(top, .01));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_pops, 0);
    }, variant: _both);

    testWidgets('for a sideways list and a slider', (tester) async {
      final controller = ScrollController(initialScrollOffset: 100);
      addTearDown(controller.dispose);
      var value = .5;
      await _open(
        tester,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 100,
              child: ListView.builder(
                controller: controller,
                scrollDirection: Axis.horizontal,
                itemExtent: 80,
                itemCount: 30,
                itemBuilder: (_, i) => Text('chip $i'),
              ),
            ),
            StatefulBuilder(
              builder: (_, setState) => Slider(
                value: value,
                onChanged: (next) => setState(() => value = next),
              ),
            ),
          ],
        ),
      );
      final top = _top(tester);
      for (final target in [find.text('chip 3'), find.byType(Slider)]) {
        final gesture = await tester.startGesture(tester.getCenter(target));
        await gesture.moveBy(const Offset(30, 2));
        await gesture.moveBy(const Offset(30, 60));
        await tester.pump();
        expect(_top(tester), closeTo(top, .01));
        await gesture.up();
        await tester.pumpAndSettle();
      }
      expect(controller.offset, lessThan(100));
      expect(value, greaterThan(.5));
    }, variant: _both);

    testWidgets('while a row is being reordered', (tester) async {
      var order = [for (var i = 0; i < 5; i++) i];
      await _open(
        tester,
        SizedBox(
          height: 400,
          child: StatefulBuilder(
            builder: (_, setState) => ReorderableListView(
              buildDefaultDragHandles: false,
              onReorderItem: (from, to) => setState(() {
                order = [...order];
                final item = order.removeAt(from);
                order.insert(to, item);
              }),
              children: [
                for (final (index, id) in order.indexed)
                  ReorderableDragStartListener(
                    key: ValueKey(id),
                    index: index,
                    child: SizedBox(height: 48, child: Text('item $id')),
                  ),
              ],
            ),
          ),
        ),
      );
      final top = _top(tester);
      final gesture = await _grab(tester, find.text('item 0'));
      for (var i = 0; i < 10; i++) {
        await _move(tester, gesture, 12);
        expect(_top(tester), closeTo(top, .01));
      }
      await gesture.up();
      await tester.pumpAndSettle();
      expect(order.first, isNot(0));
      expect(_pops, 0);
    }, variant: _both);

    testWidgets('for a list inside the list', (tester) async {
      await _open(
        tester,
        ListView(
          children: [
            SizedBox(height: 200, child: _rows(name: 'inner')),
            for (var i = 0; i < 20; i++)
              SizedBox(height: 48, child: Text('outer $i')),
          ],
        ),
      );
      final top = _top(tester);
      final gesture = await _grab(tester, find.text('inner 1'));
      await _move(tester, gesture, 120);
      expect(_top(tester), closeTo(top, .01));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_pops, 0);
    }, variant: _both);
  });

  group('fingers and other scrolls', () {
    testWidgets('a screen reader scroll moves the list only', (tester) async {
      final handle = tester.ensureSemantics();
      final controller = ScrollController(initialScrollOffset: 100);
      addTearDown(controller.dispose);
      await _open(tester, _rows(controller: controller));
      final top = _top(tester);
      tester.semantics.scrollDown();
      await tester.pumpAndSettle();
      expect(controller.offset, 0);
      expect(_top(tester), closeTo(top, .01));
      expect(_pops, 0);
      handle.dispose();
    }, variant: _both);

    for (final wait in [40, 80, 120, 160]) {
      testWidgets('scrolling $wait ms into the opening leaves it alone', (
        tester,
      ) async {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        await _open(tester, _rows(controller: controller));
        final rest = _top(tester);
        Navigator.of(_host).pop();
        await tester.pumpAndSettle();
        _pops = 0;
        kShowBottomSheet<void>(
          _host,
          maxHeightFraction: .85,
          builder: (_) => _rows(controller: controller),
        ).ignore();
        await tester.pump();
        await tester.pump(Duration(milliseconds: wait));
        final gesture = await tester.startGesture(const Offset(200, 700));
        var last = _top(tester);
        for (var i = 0; i < 6; i++) {
          await _move(tester, gesture, -15);
          expect(_top(tester), lessThanOrEqualTo(last + .01));
          last = _top(tester);
        }
        await gesture.up();
        await tester.pumpAndSettle();
        expect(_pops, 0);
        expect(_top(tester), closeTo(rest, .5));
        expect(controller.offset, greaterThan(50));
      });
    }

    testWidgets('a fling ending elsewhere keeps the sheet under the finger', (
      tester,
    ) async {
      await _open(
        tester,
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox(
              height: 80,
              child: ListView.builder(
                scrollDirection: Axis.horizontal,
                itemExtent: 80,
                itemCount: 200,
                itemBuilder: (_, i) => Text('chip $i'),
              ),
            ),
            SizedBox(height: 360, child: _rows()),
          ],
        ),
      );
      await tester.fling(find.text('chip 3'), const Offset(-150, 0), 1500);
      await tester.pump();
      final gesture = await _grab(tester, find.text('row 1'));
      await _move(tester, gesture, 330);
      final held = _top(tester);
      await tester.pumpAndSettle();
      expect(_top(tester), closeTo(held, .01));
      expect(_pops, 0);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_pops, 1);
    });

    testWidgets('a jump of the held list keeps the sheet under the finger', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      await _open(tester, _rows(controller: controller));
      final gesture = await _grab(tester, find.text('row 1'));
      await _move(tester, gesture, 400);
      final held = _top(tester);
      controller.jumpTo(0);
      await tester.pumpAndSettle();
      expect(_top(tester), closeTo(held, .01));
      expect(_pops, 0);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_pops, 1);
    });

    testWidgets('a second finger lifting does not release the grip', (
      tester,
    ) async {
      await _open(tester, _rows());
      final grip = tester.getTopLeft(find.byType(KSheetGrip));
      final gesture = await tester.startGesture(grip + const Offset(20, 10));
      await _move(tester, gesture, _slop);
      await _move(tester, gesture, 400);
      final held = _top(tester);
      final second = await tester.startGesture(
        tester.getCenter(find.text('row 2')),
        pointer: 7,
      );
      await second.up();
      await tester.pumpAndSettle();
      expect(_top(tester), closeTo(held, .01));
      expect(_pops, 0);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_pops, 1);
    });

    testWidgets('one hard flick through the top of a list does not close', (
      tester,
    ) async {
      final controller = ScrollController(initialScrollOffset: 60);
      addTearDown(controller.dispose);
      await _open(tester, _rows(controller: controller));
      final top = _top(tester);
      await tester.fling(find.text('row 5'), const Offset(0, 200), 1500);
      await tester.pumpAndSettle();
      expect(_pops, 0);
      expect(_top(tester), closeTo(top, .5));
      expect(controller.offset, 0);
      // The next one starts at the top.
      await tester.fling(find.text('row 5'), const Offset(0, 200), 1500);
      await tester.pumpAndSettle();
      expect(_pops, 1);
    }, variant: _both);

    testWidgets('past half, a flick up brings the sheet back', (tester) async {
      await _open(tester, _rows());
      final top = _top(tester);
      final gesture = await _grab(tester, find.text('row 1'));
      await _move(tester, gesture, 440);
      var time = const Duration(milliseconds: 100);
      for (var i = 0; i < 4; i++) {
        time += const Duration(milliseconds: 8);
        await gesture.moveBy(const Offset(0, -20), timeStamp: time);
      }
      await gesture.up(timeStamp: time);
      await tester.pumpAndSettle();
      expect(_pops, 0);
      expect(_top(tester), closeTo(top, .5));
    });

    testWidgets('a 500 dp/s pull of 40 dp does not close', (tester) async {
      await _open(tester, const SizedBox(height: 360, child: Text('body')));
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('body')),
      );
      var time = Duration.zero;
      for (var i = 0; i < 6; i++) {
        time += const Duration(milliseconds: 20);
        await gesture.moveBy(const Offset(0, 10), timeStamp: time);
      }
      await gesture.up(timeStamp: time);
      await tester.pumpAndSettle();
      expect(_pops, 0);
    });

    testWidgets('springs back with KSpring.snappy', (tester) async {
      await _open(tester, const SizedBox(height: 360, child: Text('body')));
      final top = _top(tester);
      final height = tester.getSize(find.byType(BottomSheet)).height;
      final gesture = await _grab(tester, find.text('body'));
      await _move(tester, gesture, 100);
      final from = _top(tester) - top;
      await _restAndUp(tester, gesture);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 80));
      final x = SpringSimulation(
        KSpring.snappy,
        1 - from / height,
        1,
        0,
      ).x(.08);
      expect(_top(tester) - top, closeTo((1 - x) * height, .5));
      await tester.pumpAndSettle();
    });

    testWidgets('no list stretches, glows or bounces at its top', (
      tester,
    ) async {
      final busy = ValueNotifier(true);
      addTearDown(busy.dispose);
      await _open(tester, _rows(), busy: busy);
      final row = tester.getTopLeft(find.text('row 0')).dy;
      final gesture = await _grab(tester, find.text('row 3'));
      await _move(tester, gesture, 150);
      expect(tester.getTopLeft(find.text('row 0')).dy, closeTo(row, .01));
      expect(find.byType(StretchingOverscrollIndicator), findsNothing);
      expect(find.byType(GlowingOverscrollIndicator), findsNothing);
      await gesture.up();
      await tester.pumpAndSettle();
    }, variant: _both);

    testWidgets('a sideways list pulled past its start leaves the sheet', (
      tester,
    ) async {
      await _open(
        tester,
        SizedBox(
          height: 200,
          child: ListView.builder(
            scrollDirection: Axis.horizontal,
            itemExtent: 80,
            itemCount: 30,
            itemBuilder: (_, i) => Text('chip $i'),
          ),
        ),
      );
      final top = _top(tester);
      final gesture = await tester.startGesture(
        tester.getCenter(find.text('chip 1')),
      );
      await gesture.moveBy(const Offset(30, 0));
      await gesture.moveBy(const Offset(120, 0));
      await tester.pump();
      expect(_top(tester), closeTo(top, .01));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(_pops, 0);
    }, variant: _both);
  });

  testWidgets('a list inside a sideways pager drags the sheet', (tester) async {
    await _open(tester, PageView(children: [_rows(), const Text('two')]));
    final gesture = await _grab(tester, find.text('row 3'));
    final start = _top(tester);
    await _move(tester, gesture, 30);
    expect(_top(tester) - start, closeTo(30, .5));
    await _restAndUp(tester, gesture);
    await tester.pumpAndSettle();
  });

  testWidgets('stacked: the child follows the finger, the parent comes back '
      'with it, one scrim', (tester) async {
    await _pumpHost(tester);
    late BuildContext parent;
    showKSheet<void>(
      _host,
      builder: (context) {
        parent = context;
        return SizedBox(height: 400, child: _rows(name: 'parent'));
      },
    ).ignore();
    await tester.pumpAndSettle();
    showKSheet<void>(
      parent,
      stacked: true,
      builder: (_) => SizedBox(height: 300, child: _rows(name: 'child')),
    ).ignore();
    await tester.pumpAndSettle();

    double parentWidth() =>
        tester.getRect(find.byType(BottomSheet).first).width;
    int scrims() => tester
        .widgetList<ModalBarrier>(find.byType(ModalBarrier))
        .where((barrier) => (barrier.color?.a ?? 0) > .01)
        .length;

    final receded = parentWidth();
    expect(receded, lessThan(400));
    final childTop = _top(tester);
    final gesture = await _grab(tester, find.text('child 2'));
    var width = parentWidth();
    for (var i = 0; i < 4; i++) {
      final before = _top(tester);
      await _move(tester, gesture, 20);
      expect(_top(tester) - before, closeTo(20, .5));
      expect(parentWidth(), greaterThan(width));
      expect(scrims(), 1);
      width = parentWidth();
    }
    await _restAndUp(tester, gesture);
    await tester.pumpAndSettle();
    expect(_top(tester), closeTo(childTop, .5));
    expect(parentWidth(), closeTo(receded, .1));
    expect(_pops, 0);
  }, variant: _both);
}
