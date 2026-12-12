import 'dart:ui' show SemanticsAction, Tristate;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'support/host.dart';

/// Holds the value like a real parent: [KSlider.onChanged] writes it back
/// unless [frozen], which models a parent that keeps pushing its own value.
class _Harness extends StatefulWidget {
  const _Harness({
    required this.log,
    this.initial = 50,
    this.locked = false,
    this.frozen = false,
    this.drag = KSliderDrag.normal,
    this.density = KSliderDensity.regular,
    this.divisions,
    this.keyStep,
    this.wheelStep,
    this.wheel = true,
    this.stepFrom,
    this.width = 200,
    this.text = true,
    this.focusOnClick = true,
  });

  final _Log log;
  final double initial;
  final bool locked;
  final bool frozen;
  final KSliderDrag drag;
  final KSliderDensity density;
  final int? divisions;
  final double? keyStep;
  final double? wheelStep;
  final bool wheel;
  final double? stepFrom;
  final double width;
  final bool text;
  final bool focusOnClick;

  @override
  State<_Harness> createState() => _HarnessState();
}

class _Log {
  final changed = <double>[];
  final committed = <double>[];
}

class _HarnessState extends State<_Harness> {
  late double value = widget.initial;

  @override
  Widget build(BuildContext context) => Center(
    child: SizedBox(
      width: widget.width,
      child: KSlider(
        value: value,
        max: 100,
        divisions: widget.divisions,
        keyStep: widget.keyStep,
        wheelStep: widget.wheelStep,
        wheel: widget.wheel,
        drag: widget.drag,
        density: widget.density,
        stepFrom: widget.stepFrom,
        semanticLabel: 'Level',
        focusOnClick: widget.focusOnClick,
        valueToText: widget.text ? (v) => '${v.round()} percent' : null,
        onChanged: widget.locked
            ? null
            : (v) {
                widget.log.changed.add(v);
                if (!widget.frozen) setState(() => value = v);
              },
        onCommitted: widget.log.committed.add,
      ),
    ),
  );
}

Future<void> _pump(WidgetTester tester, Widget child) async {
  useWindow(tester, const Size(400, 800));
  await tester.pumpWidget(host(child));
}

Slider _sdk(WidgetTester tester) => tester.widget<Slider>(find.byType(Slider));

Future<void> _key(WidgetTester tester, LogicalKeyboardKey key) async {
  await tester.sendKeyEvent(key);
  await tester.pump();
}

/// Gives the slider keyboard focus without touching it.
Future<void> _focus(WidgetTester tester) async {
  tester
      .widget<Focus>(
        find
            .descendant(of: find.byType(Slider), matching: find.byType(Focus))
            .last,
      )
      .focusNode!
      .requestFocus();
  await tester.pump();
}

Future<void> _wheel(WidgetTester tester, double dy) async {
  final pointer = TestPointer(1, PointerDeviceKind.mouse);
  await tester.sendEventToBinding(
    pointer.hover(tester.getCenter(find.byType(KSlider))),
  );
  await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
  await tester.pump();
}

void main() {
  group('look', () {
    testWidgets('track 4, round thumb, primary and secondaryContainer', (
      tester,
    ) async {
      await _pump(tester, _Harness(log: _Log()));
      final theme = tester.widget<SliderTheme>(find.byType(SliderTheme)).data;
      final scheme = Theme.of(tester.element(find.byType(KSlider))).colorScheme;
      expect(theme.trackHeight, 4);
      expect(theme.activeTrackColor, scheme.primary);
      expect(theme.inactiveTrackColor, scheme.secondaryContainer);
      expect(theme.overlayShape, SliderComponentShape.noOverlay);
      expect(
        (theme.thumbShape! as RoundSliderThumbShape).enabledThumbRadius,
        10,
      );
    });

    testWidgets('a divided slider draws no tick marks', (tester) async {
      await _pump(tester, _Harness(log: _Log(), divisions: 15));
      final theme = tester.widget<SliderTheme>(find.byType(SliderTheme)).data;
      expect(theme.tickMarkShape, SliderTickMarkShape.noTickMark);
      expect(tester.widget<Slider>(find.byType(Slider)).divisions, 15);
    });

    testWidgets('compact density keeps the small thumb', (tester) async {
      await _pump(
        tester,
        _Harness(log: _Log(), density: KSliderDensity.compact),
      );
      final theme = tester.widget<SliderTheme>(find.byType(SliderTheme)).data;
      expect(
        (theme.thumbShape! as RoundSliderThumbShape).enabledThumbRadius,
        6,
      );
    });
  });

  group('semantics', () {
    testWidgets('label, value text, increase and decrease commit', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final log = _Log();
      await _pump(tester, _Harness(log: log, keyStep: 5));
      final node = find.semantics.byLabel('Level').evaluate().single;
      expect(node.value, '50 percent');
      expect(node.increasedValue, '55 percent');
      expect(node.decreasedValue, '45 percent');
      expect(node.flagsCollection.isEnabled, Tristate.isTrue);
      tester.semantics.increase(find.semantics.byLabel('Level'));
      await tester.pump();
      tester.semantics.decrease(find.semantics.byLabel('Level'));
      await tester.pump();
      tester.semantics.decrease(find.semantics.byLabel('Level'));
      await tester.pump();
      expect(log.changed, [55, 50, 45]);
      expect(log.committed, [55, 50, 45]);
      handle.dispose();
    });

    testWidgets('a locked slider is announced as disabled and has no actions', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, _Harness(log: _Log(), locked: true));
      final node = find.semantics.byLabel('Level').evaluate().single;
      expect(node.flagsCollection.isEnabled, Tristate.isFalse);
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.increase),
        false,
      );
      expect(
        node.getSemanticsData().hasAction(SemanticsAction.decrease),
        false,
      );
      handle.dispose();
    });
  });

  group('keys', () {
    testWidgets('all four arrows step by keyStep and commit each step', (
      tester,
    ) async {
      final log = _Log();
      await _pump(tester, _Harness(log: log, keyStep: 5));
      await _focus(tester);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.arrowUp);
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      await _key(tester, LogicalKeyboardKey.arrowDown);
      expect(log.changed, [55, 60, 55, 50]);
      expect(log.committed, [55, 60, 55, 50]);
    });

    testWidgets('Page Up / Page Down move a tenth, Home / End the ends', (
      tester,
    ) async {
      final log = _Log();
      await _pump(tester, _Harness(log: log, keyStep: 1));
      await _focus(tester);
      await _key(tester, LogicalKeyboardKey.pageUp);
      await _key(tester, LogicalKeyboardKey.pageDown);
      await _key(tester, LogicalKeyboardKey.home);
      await _key(tester, LogicalKeyboardKey.end);
      expect(log.committed, [60, 50, 0, 100]);
    });

    testWidgets('results snap to the divisions and clamp to the range', (
      tester,
    ) async {
      final log = _Log();
      await _pump(
        tester,
        _Harness(log: log, initial: 90, divisions: 4, keyStep: 7),
      );
      await _focus(tester);
      // 90 + 7 = 97: the nearest of the five stops (0, 25, ... 100) is 100.
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(log.committed, [100], reason: 'clamped, no second report');
      // Seven back from 100 is 93: the nearest of the five stops is 100.
      await _key(tester, LogicalKeyboardKey.arrowLeft);
      expect(log.committed, [100]);
      await _key(tester, LogicalKeyboardKey.home);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(log.committed, [100, 0], reason: '7 from 0 is still stop 0');
    });

    testWidgets('a locked slider takes no focus and ignores keys', (
      tester,
    ) async {
      final log = _Log();
      await _pump(tester, _Harness(log: log, locked: true));
      await _focus(tester);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      await _key(tester, LogicalKeyboardKey.end);
      expect(log.changed, isEmpty);
      expect(log.committed, isEmpty);
      expect(FocusManager.instance.primaryFocus?.debugLabel, isNot('KSlider'));
    });

    testWidgets('a key with Alt held is left to the app', (tester) async {
      final log = _Log();
      await _pump(tester, _Harness(log: log, keyStep: 5));
      await _focus(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
      expect(log.changed, isEmpty);
    });
  });

  group('wheel', () {
    testWidgets('one step per 40 px, up raises, each step commits', (
      tester,
    ) async {
      final log = _Log();
      await _pump(tester, _Harness(log: log, wheelStep: 5));
      await _wheel(tester, -20);
      expect(log.committed, isEmpty, reason: 'not yet 40 px');
      await _wheel(tester, -20);
      expect(log.committed, [55]);
      await _wheel(tester, 120);
      expect(log.committed, [55, 50]);
    });

    testWidgets('a locked slider or wheel: false ignores the wheel', (
      tester,
    ) async {
      final log = _Log();
      await _pump(tester, _Harness(log: log, locked: true));
      await _wheel(tester, -120);
      await _pump(tester, _Harness(log: log, wheel: false));
      await _wheel(tester, -120);
      expect(log.changed, isEmpty);
    });

    testWidgets('a two-finger swipe steps like the wheel', (tester) async {
      final log = _Log();
      await _pump(
        tester,
        _Harness(log: log, wheelStep: 5, drag: KSliderDrag.exclusive),
      );
      final pointer = TestPointer(2, PointerDeviceKind.trackpad);
      final at = tester.getCenter(find.byType(KSlider));
      await tester.sendEventToBinding(pointer.panZoomStart(at));
      await tester.sendEventToBinding(
        pointer.panZoomUpdate(at, pan: const Offset(0, 45)),
      );
      await tester.sendEventToBinding(pointer.panZoomEnd());
      await tester.pump();
      expect(log.committed, [55], reason: 'fingers down = content down = up');
    });
  });

  group('drag', () {
    testWidgets('normal: changes while dragging, commits once on release', (
      tester,
    ) async {
      final log = _Log();
      await _pump(tester, _Harness(log: log));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(KSlider)),
      );
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      await gesture.moveBy(const Offset(20, 0));
      await tester.pump();
      expect(log.changed.length, greaterThanOrEqualTo(2));
      expect(log.committed, isEmpty);
      await gesture.up();
      await tester.pump();
      expect(log.committed, [log.changed.last]);
    });

    testWidgets('a drag shows the finger, not the parent value; after release '
        'the parent value shows again', (tester) async {
      final log = _Log();
      await _pump(tester, _Harness(log: log, frozen: true));
      expect(_sdk(tester).value, 50);
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(KSlider)),
      );
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(_sdk(tester).value, greaterThan(50));
      await gesture.up();
      await tester.pump();
      expect(_sdk(tester).value, 50);
    });

    testWidgets('a cancelled drag does not stay stuck', (tester) async {
      final log = _Log();
      await _pump(tester, _Harness(log: log, frozen: true));
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(KSlider)),
      );
      await gesture.moveBy(const Offset(60, 0));
      await tester.pump();
      await gesture.cancel();
      await tester.pump();
      expect(_sdk(tester).value, 50, reason: 'back on the parent value');
      for (final drag in [
        KSliderDrag.exclusive,
        KSliderDrag.relativeSideways,
      ]) {
        await _pump(tester, _Harness(log: _Log(), frozen: true, drag: drag));
        final g = await tester.startGesture(
          tester.getCenter(find.byType(KSlider)),
        );
        await g.moveBy(const Offset(60, 0));
        await g.moveBy(const Offset(20, 0));
        await tester.pump();
        await g.cancel();
        await tester.pump();
        expect(_sdk(tester).value, 50, reason: '$drag');
      }
    });

    testWidgets('locked or removed mid-drag is safe', (tester) async {
      for (final drag in KSliderDrag.values) {
        final log = _Log();
        await _pump(tester, _Harness(log: log, drag: drag));
        final g = await tester.startGesture(
          tester.getCenter(find.byType(KSlider)),
        );
        await g.moveBy(const Offset(60, 0));
        await g.moveBy(const Offset(20, 0));
        await tester.pump();
        await tester.pumpWidget(
          host(_Harness(log: log, drag: drag, locked: true)),
        );
        await g.moveBy(const Offset(20, 0));
        await g.up();
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$drag locked');
        await tester.pumpWidget(host(const SizedBox()));
        expect(tester.takeException(), isNull, reason: '$drag removed');
      }
    });

    testWidgets('exclusive: a tap sets the value and commits', (tester) async {
      final log = _Log();
      await _pump(tester, _Harness(log: log, drag: KSliderDrag.exclusive));
      await tester.tapAt(
        tester.getTopLeft(find.byType(KSlider)) + const Offset(150, 10),
      );
      await tester.pump();
      expect(log.committed.length, 1);
      expect(log.committed.single, greaterThan(60));
    });

    testWidgets('relativeSideways: a tap changes and commits nothing', (
      tester,
    ) async {
      final log = _Log();
      await _pump(
        tester,
        _Harness(log: log, drag: KSliderDrag.relativeSideways),
      );
      await tester.tapAt(
        tester.getTopLeft(find.byType(KSlider)) + const Offset(190, 10),
      );
      await tester.pump();
      expect(log.changed, isEmpty);
      expect(log.committed, isEmpty);
    });

    testWidgets('relativeSideways: counted from the value, first change does '
        'not jump by the touch slop', (tester) async {
      final log = _Log();
      await _pump(
        tester,
        _Harness(log: log, drag: KSliderDrag.relativeSideways, width: 220),
      );
      final g = await tester.startGesture(
        tester.getCenter(find.byType(KSlider)),
      );
      // Crosses the slop in one move: nothing changes yet.
      await g.moveBy(const Offset(30, 0));
      await tester.pump();
      expect(log.changed, isEmpty);
      // 10 px of a 200 px track (width minus the thumb padding) = 5 points.
      await g.moveBy(const Offset(10, 0));
      await tester.pump();
      expect(log.changed.first, closeTo(55, 0.01));
      await g.up();
      await tester.pump();
      expect(log.committed, [log.changed.last]);
    });

    testWidgets('relativeSideways: starts from stepFrom when given', (
      tester,
    ) async {
      final log = _Log();
      await _pump(
        tester,
        _Harness(
          log: log,
          initial: 0,
          stepFrom: 40,
          drag: KSliderDrag.relativeSideways,
          width: 220,
        ),
      );
      final g = await tester.startGesture(
        tester.getCenter(find.byType(KSlider)),
      );
      await g.moveBy(const Offset(30, 0));
      await g.moveBy(const Offset(20, 0));
      await tester.pump();
      expect(log.changed.first, closeTo(50, 0.01));
      await g.up();
    });

    testWidgets('relativeSideways: a vertical drag scrolls the page', (
      tester,
    ) async {
      final log = _Log();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          ListView(
            controller: controller,
            children: [
              const SizedBox(height: 300),
              SizedBox(
                height: 60,
                child: _Harness(log: log, drag: KSliderDrag.relativeSideways),
              ),
              const SizedBox(height: 1500),
            ],
          ),
        ),
      );
      await tester.drag(find.byType(KSlider), const Offset(0, -150));
      await tester.pump();
      expect(controller.offset, greaterThan(0));
      expect(log.changed, isEmpty);
    });
  });

  group('relativeSideways with nothing to scroll', () {
    Future<_Log> pumpFixed(WidgetTester tester) async {
      final log = _Log();
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          Center(
            child: SizedBox(
              height: 60,
              child: _Harness(log: log, drag: KSliderDrag.relativeSideways),
            ),
          ),
        ),
      );
      return log;
    }

    Future<void> swipe(WidgetTester tester, Offset step, int times) async {
      final g = await tester.startGesture(
        tester.getCenter(find.byType(KSlider)),
      );
      for (var i = 0; i < times; i++) {
        await g.moveBy(step);
      }
      await tester.pump();
      await g.up();
      await tester.pump();
    }

    testWidgets('a mostly vertical swipe never changes the value', (
      tester,
    ) async {
      final log = await pumpFixed(tester);
      await swipe(tester, const Offset(1, 4), 30);
      await swipe(tester, const Offset(1, -4), 30);
      await swipe(tester, const Offset(0, 6), 20);
      expect(log.changed, isEmpty);
      expect(log.committed, isEmpty);
    });

    testWidgets('a swipe that turns back or sideways later stays refused', (
      tester,
    ) async {
      final log = await pumpFixed(tester);
      // 72 down and back up with 18 of drift: still a vertical gesture.
      var g = await tester.startGesture(tester.getCenter(find.byType(KSlider)));
      for (var i = 0; i < 18; i++) {
        await g.moveBy(const Offset(1, 4));
      }
      for (var i = 0; i < 18; i++) {
        await g.moveBy(const Offset(0, -4));
      }
      await g.up();
      // 60 down, then 96 sideways.
      g = await tester.startGesture(tester.getCenter(find.byType(KSlider)));
      for (var i = 0; i < 15; i++) {
        await g.moveBy(const Offset(0, 4));
      }
      for (var i = 0; i < 24; i++) {
        await g.moveBy(const Offset(4, 0));
      }
      await g.up();
      await tester.pump();
      expect(log.changed, isEmpty);
    });

    testWidgets('a steep trackpad swipe never changes the value', (
      tester,
    ) async {
      final log = await pumpFixed(tester);
      final pad = TestPointer(7, PointerDeviceKind.trackpad);
      final at = tester.getCenter(find.byType(KSlider));
      await tester.sendEventToBinding(pad.panZoomStart(at));
      for (var i = 1; i <= 30; i++) {
        await tester.sendEventToBinding(
          pad.panZoomUpdate(at, pan: Offset(i.toDouble(), i * 4.0)),
        );
      }
      await tester.sendEventToBinding(pad.panZoomEnd());
      expect(log.changed, isEmpty);
    });

    testWidgets('a second finger decides by its own movement', (tester) async {
      final log = await pumpFixed(tester);
      final at = tester.getCenter(find.byType(KSlider));
      // The first finger goes 40 down and lifts; the second drags sideways.
      final first = await tester.startGesture(at, pointer: 1);
      for (var i = 0; i < 10; i++) {
        await first.moveBy(const Offset(0, 4));
      }
      final second = await tester.startGesture(at, pointer: 2);
      for (var i = 0; i < 20; i++) {
        await second.moveBy(const Offset(4, 0));
      }
      await second.up();
      await first.up();
      await tester.pump();
      expect(log.changed, isNotEmpty);
      // A resting first finger and a steep second one: no change.
      log.changed.clear();
      final rest = await tester.startGesture(at, pointer: 3);
      final steep = await tester.startGesture(at, pointer: 4);
      for (var i = 0; i < 20; i++) {
        await steep.moveBy(const Offset(1, 5));
      }
      await steep.up();
      await rest.up();
      await tester.pump();
      expect(log.changed, isEmpty);
    });

    testWidgets('a swipe more sideways than vertical still drags', (
      tester,
    ) async {
      final log = await pumpFixed(tester);
      await swipe(tester, const Offset(4, 1), 30);
      expect(log.changed, isNotEmpty);
    });

    testWidgets('a flat drag still drags', (tester) async {
      final log = await pumpFixed(tester);
      await swipe(tester, const Offset(5, 0), 20);
      expect(log.changed, isNotEmpty);
    });
  });

  group('inside a bottom sheet', () {
    Future<void> openSheet(WidgetTester tester, _Log log) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showKSheet<void>(
                context,
                alwaysBottom: true,
                builder: (_) => Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 60, child: Text('Sheet title')),
                      const SizedBox(height: 40),
                      SizedBox(
                        height: 48,
                        child: _Harness(log: log, drag: KSliderDrag.exclusive),
                      ),
                      const SizedBox(height: 120),
                    ],
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
    }

    testWidgets('exclusive: diagonal and vertical drags only change the value '
        'and the sheet stays; a drag from the title closes it', (tester) async {
      final log = _Log();
      await openSheet(tester, log);
      final at = tester.getCenter(find.byType(KSlider));
      await tester.dragFrom(at, const Offset(60, 160));
      await tester.pumpAndSettle();
      expect(find.text('Sheet title'), findsOneWidget);
      await tester.dragFrom(at, const Offset(0, 300));
      await tester.pumpAndSettle();
      expect(find.text('Sheet title'), findsOneWidget);
      expect(log.changed, isNotEmpty);

      await tester.fling(find.text('Sheet title'), const Offset(0, 500), 2000);
      await tester.pumpAndSettle();
      expect(find.text('Sheet title'), findsNothing);
    });
  });

  group('touch height', () {
    testWidgets('a regular slider is at least 48 high, a compact one is not', (
      tester,
    ) async {
      for (final drag in KSliderDrag.values) {
        await _pump(tester, _Harness(log: _Log(), drag: drag));
        expect(
          tester.getSize(find.byType(KSlider)).height,
          greaterThanOrEqualTo(48),
          reason: '$drag',
        );
      }
      // Unbounded height: the compact minimum. Bounded: it fills the parent,
      // so the hit area is the parent's, as a bar expects.
      for (final drag in KSliderDrag.values) {
        await _pump(
          tester,
          Column(
            children: [
              KSlider(
                value: 50,
                max: 100,
                drag: drag,
                density: KSliderDensity.compact,
                onChanged: (_) {},
              ),
              SizedBox(
                height: 88,
                child: KSlider(
                  value: 50,
                  max: 100,
                  drag: drag,
                  density: KSliderDensity.compact,
                  onChanged: (_) {},
                ),
              ),
            ],
          ),
        );
        final sizes = tester
            .widgetList(find.byType(KSlider))
            .map((w) => tester.getSize(find.byWidget(w)).height);
        expect(sizes.toList(), [24, 88], reason: '$drag');
      }
    });

    testWidgets('a press 16 dp off the track centre still drags the value', (
      tester,
    ) async {
      for (final drag in [KSliderDrag.normal, KSliderDrag.exclusive]) {
        final log = _Log();
        await _pump(tester, _Harness(log: log, drag: drag));
        final at = tester.getCenter(find.byType(KSlider)) - const Offset(0, 16);
        final g = await tester.startGesture(at);
        await g.moveBy(const Offset(30, 0));
        await g.moveBy(const Offset(30, 0));
        await g.up();
        await tester.pump();
        expect(log.committed, isNotEmpty, reason: '$drag');
      }
    });
  });

  group('second finger', () {
    testWidgets('relativeSideways: a second finger far away does not jump', (
      tester,
    ) async {
      final log = _Log();
      await _pump(
        tester,
        _Harness(log: log, drag: KSliderDrag.relativeSideways),
      );
      final at = tester.getCenter(find.byType(KSlider));
      final one = await tester.startGesture(at);
      await one.moveBy(const Offset(30, 0));
      await one.moveBy(const Offset(2, 0));
      await tester.pump();
      final before = log.changed.last;
      final two = await tester.startGesture(at + const Offset(150, 0));
      await two.moveBy(const Offset(1, 0));
      await tester.pump();
      expect(log.changed.last, closeTo(before, 2));
      await two.up();
      await one.up();
    });

    testWidgets('exclusive: a second finger on the slider cannot pull the '
        'sheet shut; the first lifting commits once', (tester) async {
      final log = _Log();
      await _openSheet(tester, log);
      final at = tester.getCenter(find.byType(KSlider));
      final one = await tester.startGesture(at);
      await one.moveBy(const Offset(20, 0));
      final two = await tester.startGesture(
        at + const Offset(40, 0),
        pointer: 2,
      );
      await two.moveBy(const Offset(0, 120));
      await two.moveBy(const Offset(0, 200));
      await tester.pump();
      expect(find.text('Sheet title'), findsOneWidget);
      await one.up();
      await tester.pump();
      expect(log.committed.length, 1);
      final changes = log.changed.length;
      await two.moveBy(const Offset(60, 0));
      await tester.pump();
      expect(log.changed.length, changes, reason: 'second finger is ignored');
      await two.up();
      await tester.pumpAndSettle();
      expect(log.committed.length, 1);
      expect(find.text('Sheet title'), findsOneWidget);
    });
  });

  group('touch slop and taps', () {
    Future<ScrollController> pumpInList(
      WidgetTester tester,
      _Log log, {
      double slop = 8,
    }) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                gestureSettings: DeviceGestureSettings(touchSlop: slop),
              ),
              child: ListView(
                controller: controller,
                children: [
                  const SizedBox(height: 300),
                  SizedBox(
                    height: 60,
                    child: _Harness(
                      log: log,
                      drag: KSliderDrag.relativeSideways,
                      width: 220,
                    ),
                  ),
                  const SizedBox(height: 1500),
                ],
              ),
            ),
          ),
        ),
      );
      return controller;
    }

    testWidgets('relativeSideways uses the device slop: a drag 30 degrees off '
        'horizontal changes the value and the page stays', (tester) async {
      final log = _Log();
      final controller = await pumpInList(tester, log);
      final g = await tester.startGesture(
        tester.getCenter(find.byType(KSlider)),
      );
      for (var i = 0; i < 4; i++) {
        await g.moveBy(const Offset(13, 7.5));
        await tester.pump();
      }
      await g.up();
      await tester.pump();
      expect(log.changed, isNotEmpty);
      expect(controller.offset, 0);
    });

    testWidgets('relativeSideways keeps the movement after the slop', (
      tester,
    ) async {
      final log = _Log();
      await pumpInList(tester, log);
      final g = await tester.startGesture(
        tester.getCenter(find.byType(KSlider)),
      );
      await g.moveBy(const Offset(20, 0));
      await tester.pump();
      await g.moveBy(const Offset(20, 0));
      await tester.pump();
      expect(log.changed, isNotEmpty);
      // 20 px past the slop of 8, 200 px track: 0.5 per px.
      expect(log.changed.last, greaterThan(50));
      await g.up();
    });

    testWidgets('a tap with jitter changes and commits nothing', (
      tester,
    ) async {
      final log = _Log();
      await _pump(
        tester,
        _Harness(log: log, drag: KSliderDrag.relativeSideways),
      );
      final g = await tester.startGesture(
        tester.getCenter(find.byType(KSlider)),
      );
      await g.moveBy(const Offset(3, 1));
      await g.up();
      await tester.pump();
      expect(log.changed, isEmpty);
      expect(log.committed, isEmpty);
    });

    testWidgets('a right click on an exclusive slider does nothing', (
      tester,
    ) async {
      final log = _Log();
      await _pump(tester, _Harness(log: log, drag: KSliderDrag.exclusive));
      final g = await tester.startGesture(
        tester.getTopLeft(find.byType(KSlider)) + const Offset(180, 24),
        kind: PointerDeviceKind.mouse,
        buttons: kSecondaryMouseButton,
      );
      await g.up();
      await tester.pump();
      expect(log.changed, isEmpty);
      expect(log.committed, isEmpty);
    });
  });

  group('trackpad and wheel', () {
    Future<void> swipe(WidgetTester tester, Finder at, double dy) async {
      final pointer = TestPointer(3, PointerDeviceKind.trackpad);
      final centre = tester.getCenter(at);
      await tester.sendEventToBinding(pointer.panZoomStart(centre));
      for (var i = 1; i <= 8; i++) {
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(centre, pan: Offset(0, dy * i / 8)),
        );
        await tester.pump();
      }
      await tester.sendEventToBinding(pointer.panZoomEnd());
      await tester.pump();
    }

    testWidgets('exclusive: a trackpad swipe steps the value and the sheet '
        'stays', (tester) async {
      final log = _Log();
      await _openSheet(tester, log);
      await swipe(tester, find.byType(KSlider), 200);
      expect(find.text('Sheet title'), findsOneWidget);
      expect(log.committed, isNotEmpty);
    });

    testWidgets('relativeSideways: a trackpad swipe scrolls the page and '
        'does not step; a wheel steps', (tester) async {
      final log = _Log();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          ListView(
            controller: controller,
            children: [
              const SizedBox(height: 300),
              SizedBox(
                height: 60,
                child: _Harness(log: log, drag: KSliderDrag.relativeSideways),
              ),
              const SizedBox(height: 1500),
            ],
          ),
        ),
      );
      await swipe(tester, find.byType(KSlider), -200);
      expect(controller.offset, greaterThan(0));
      expect(log.committed, isEmpty);
      await _wheel(tester, -120);
      expect(log.committed, isNotEmpty);
    });

    testWidgets('a locked slider lets the wheel scroll the page', (
      tester,
    ) async {
      final controller = ScrollController();
      addTearDown(controller.dispose);
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          ListView(
            controller: controller,
            children: [
              const SizedBox(height: 300),
              SizedBox(height: 60, child: _Harness(log: _Log(), locked: true)),
              const SizedBox(height: 1500),
            ],
          ),
        ),
      );
      await _wheel(tester, 120);
      expect(controller.offset, greaterThan(0));
    });
  });

  group('precise pointer direction', () {
    Future<_Log> pumpBar(WidgetTester tester) async {
      final log = _Log();
      await _pump(
        tester,
        _Harness(log: log, drag: KSliderDrag.relativeSideways, width: 220),
      );
      return log;
    }

    testWidgets('mouse: a stray first pixel vertical, then 100 px sideways, '
        'changes the value', (tester) async {
      final log = await pumpBar(tester);
      final g = await tester.startGesture(
        tester.getCenter(find.byType(KSlider)),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(0.3, 1.2));
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await g.moveBy(const Offset(10, 0));
        await tester.pump();
      }
      await g.up();
      await tester.pump();
      expect(log.changed, isNotEmpty);
    });

    testWidgets('mouse: 45 degrees or steeper after 6 px stays refused', (
      tester,
    ) async {
      final log = await pumpBar(tester);
      final g = await tester.startGesture(
        tester.getCenter(find.byType(KSlider)),
        kind: PointerDeviceKind.mouse,
      );
      await g.moveBy(const Offset(4, 5));
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await g.moveBy(const Offset(10, 0));
        await tester.pump();
      }
      await g.up();
      await tester.pump();
      expect(log.changed, isEmpty);
    });

    testWidgets('touch: still decided at the device slop', (tester) async {
      final log = await pumpBar(tester);
      final g = await tester.startGesture(
        tester.getCenter(find.byType(KSlider)),
      );
      await g.moveBy(const Offset(1, 3));
      await tester.pump();
      for (var i = 0; i < 10; i++) {
        await g.moveBy(const Offset(10, 0));
        await tester.pump();
      }
      await g.up();
      await tester.pump();
      expect(log.changed, isNotEmpty);
    });
  });

  group('values', () {
    testWidgets('all 31 stops of 0.5 to 2 are clean literals from keys and '
        'from an exclusive drag', (tester) async {
      final stops = [
        for (var i = 0; i <= 30; i++)
          double.parse((0.5 + 0.05 * i).toStringAsFixed(2)),
      ];
      final seen = <double>[];
      var value = 0.5;
      late StateSetter set;
      await _pump(
        tester,
        StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return Center(
              child: SizedBox(
                width: 330,
                child: KSlider(
                  value: value,
                  min: 0.5,
                  max: 2,
                  divisions: 30,
                  drag: KSliderDrag.exclusive,
                  onChanged: (v) {
                    seen.add(v);
                    set(() => value = v);
                  },
                ),
              ),
            );
          },
        ),
      );
      await _focus(tester);
      for (var i = 0; i < 30; i++) {
        await _key(tester, LogicalKeyboardKey.arrowRight);
      }
      expect(seen, stops.sublist(1));
      seen.clear();
      // A tap on every stop's x position.
      final box = tester.getTopLeft(find.byType(KSlider));
      for (var i = 0; i <= 30; i++) {
        await tester.tapAt(box + Offset(10 + 310 * i / 30, 24));
        await tester.pump();
      }
      for (final v in seen) {
        expect(stops, contains(v));
      }
    });

    testWidgets('a vertical drag on one stop reports it once', (tester) async {
      final log = _Log();
      await _openSheet(tester, log);
      final g = await tester.startGesture(
        tester.getCenter(find.byType(KSlider)),
      );
      for (var i = 0; i < 10; i++) {
        await g.moveBy(const Offset(0, 8));
        await tester.pump();
      }
      await g.up();
      expect(log.changed.length, lessThanOrEqualTo(1));
      expect(log.committed.length, 1);
    });

    testWidgets('without valueToText a reader gets a percentage', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await _pump(tester, _Harness(log: _Log(), text: false));
      expect(find.semantics.byLabel('Level').evaluate().single.value, '50%');
      handle.dispose();
    });

    testWidgets('muted: announced steps equal what the actions do', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      final log = _Log();
      await _pump(
        tester,
        _Harness(log: log, initial: 0, stepFrom: 40, keyStep: 5),
      );
      final node = find.semantics.byLabel('Level').evaluate().single;
      expect(node.value, '0 percent');
      expect(node.increasedValue, '45 percent');
      expect(node.decreasedValue, '35 percent');
      tester.semantics.decrease(find.semantics.byLabel('Level'));
      await tester.pump();
      expect(log.changed, [35]);
      handle.dispose();
    });
  });

  group('frames and focus', () {
    testWidgets('a step asks for a frame; a refused step does not linger', (
      tester,
    ) async {
      final log = _Log();
      await _pump(tester, _Harness(log: log, frozen: true, wheelStep: 5));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(
        pointer.hover(tester.getCenter(find.byType(KSlider))),
      );
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
      expect(tester.binding.hasScheduledFrame, isTrue);
      await tester.pump();
      await tester.sendEventToBinding(pointer.scroll(const Offset(0, -120)));
      await tester.pump();
      expect(log.changed, [55, 55], reason: 'second step counts from 50');
    });

    testWidgets('focusOnClick: false leaves the keys alone after a click', (
      tester,
    ) async {
      final log = _Log();
      await _pump(tester, _Harness(log: log, focusOnClick: false));
      await tester.tapAt(
        tester.getCenter(find.byType(KSlider)),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      log.changed.clear();
      expect(
        FocusManager.instance.primaryFocus?.debugLabel,
        isNot('KSlider'),
        reason: 'the click gave no focus to the slider',
      );
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(log.changed, isEmpty);
    });

    testWidgets('a click takes focus by default and the keys then move it', (
      tester,
    ) async {
      final log = _Log();
      await _pump(tester, _Harness(log: log));
      await tester.tapAt(
        tester.getCenter(find.byType(KSlider)),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      log.changed.clear();
      await _key(tester, LogicalKeyboardKey.end);
      expect(log.changed, [100]);
    });

    testWidgets('the ring shows for the keyboard only and hugs the track', (
      tester,
    ) async {
      await _pump(
        tester,
        _Harness(log: _Log(), drag: KSliderDrag.exclusive, keyStep: 5),
      );
      bool ring() => tester.widget<KFocusRing>(find.byType(KFocusRing)).visible;
      await _focus(tester);
      await _key(tester, LogicalKeyboardKey.arrowRight);
      expect(ring(), isTrue);
      expect(tester.getSize(find.byType(KFocusRing)).height, lessThan(30));
      await tester.tapAt(
        tester.getCenter(find.byType(KSlider)),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pump();
      expect(ring(), isFalse);
    });

    testWidgets('the hand cursor shows over an enabled custom slider', (
      tester,
    ) async {
      await _pump(tester, _Harness(log: _Log(), drag: KSliderDrag.exclusive));
      final region = tester.widget<MouseRegion>(
        find
            .descendant(
              of: find.byType(KSlider),
              matching: find.byType(MouseRegion),
            )
            .first,
      );
      expect(region.cursor, SystemMouseCursors.click);
    });

    testWidgets('in a Row without Expanded a tap maps to the real width', (
      tester,
    ) async {
      final log = _Log();
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          Row(
            children: [
              KSlider(
                value: 50,
                max: 100,
                drag: KSliderDrag.exclusive,
                onChanged: log.changed.add,
              ),
            ],
          ),
        ),
      );
      final box = tester.getRect(find.byType(KSlider));
      await tester.tapAt(box.centerLeft + Offset(box.width * 0.25, 0));
      await tester.pump();
      expect(log.changed.last, lessThan(40));
    });
  });

  group('cancel, lock and removal while a finger is down', () {
    testWidgets('a lock mid-drag commits nothing; removal with the finger '
        'still down is safe', (tester) async {
      for (final drag in KSliderDrag.values) {
        final log = _Log();
        await _pump(tester, _Harness(log: log, drag: drag));
        final g = await tester.startGesture(
          tester.getCenter(find.byType(KSlider)),
        );
        await g.moveBy(const Offset(30, 0));
        await g.moveBy(const Offset(30, 0));
        await tester.pump();
        await tester.pumpWidget(
          host(_Harness(log: log, drag: drag, locked: true)),
        );
        await g.moveBy(const Offset(20, 0));
        await g.up();
        await tester.pump();
        expect(log.committed, isEmpty, reason: '$drag locked');

        final g2 = await tester.startGesture(
          tester.getCenter(find.byType(KSlider)),
        );
        await g2.moveBy(const Offset(30, 0));
        await g2.moveBy(const Offset(30, 0));
        await tester.pumpWidget(host(const SizedBox()));
        await g2.moveBy(const Offset(20, 0));
        await g2.up();
        await tester.pump();
        expect(tester.takeException(), isNull, reason: '$drag removed');
      }
    });

    testWidgets('a pointer cancel saves the value already reported', (
      tester,
    ) async {
      for (final drag in KSliderDrag.values) {
        final log = _Log();
        await _pump(tester, _Harness(log: log, drag: drag));
        final g = await tester.startGesture(
          tester.getCenter(find.byType(KSlider)),
        );
        await g.moveBy(const Offset(30, 0));
        await g.moveBy(const Offset(30, 0));
        await tester.pump();
        await g.cancel();
        await tester.pump();
        expect(log.committed, [log.changed.last], reason: '$drag');
      }
    });
  });

  group('locked slider claims nothing', () {
    testWidgets('a locked exclusive slider lets the sheet be dragged shut', (
      tester,
    ) async {
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          Builder(
            builder: (context) => TextButton(
              onPressed: () => showKSheet<void>(
                context,
                alwaysBottom: true,
                builder: (_) => Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const SizedBox(height: 60, child: Text('Sheet title')),
                      _Harness(
                        log: _Log(),
                        drag: KSliderDrag.exclusive,
                        locked: true,
                      ),
                      const SizedBox(height: 120),
                    ],
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      await tester.fling(find.byType(KSlider), const Offset(0, 500), 2000);
      await tester.pumpAndSettle();
      expect(find.text('Sheet title'), findsNothing);
    });

    testWidgets('a locked slider lets the page scroll from it', (tester) async {
      for (final drag in KSliderDrag.values) {
        final controller = ScrollController();
        addTearDown(controller.dispose);
        useWindow(tester, const Size(400, 800));
        await tester.pumpWidget(
          host(
            ListView(
              controller: controller,
              children: [
                const SizedBox(height: 300),
                SizedBox(
                  height: 60,
                  child: _Harness(log: _Log(), drag: drag, locked: true),
                ),
                const SizedBox(height: 1500),
              ],
            ),
          ),
        );
        await tester.drag(find.byType(KSlider), const Offset(0, -150));
        await tester.pump();
        expect(controller.offset, greaterThan(0), reason: '$drag');
      }
    });
  });

  group('normal drag in a page', () {
    testWidgets('a trackpad swipe scrolls the page and does not step; the '
        'wheel steps', (tester) async {
      final log = _Log();
      final controller = ScrollController();
      addTearDown(controller.dispose);
      useWindow(tester, const Size(400, 800));
      await tester.pumpWidget(
        host(
          ListView(
            controller: controller,
            children: [
              const SizedBox(height: 300),
              SizedBox(height: 60, child: _Harness(log: log)),
              const SizedBox(height: 1500),
            ],
          ),
        ),
      );
      final pointer = TestPointer(3, PointerDeviceKind.trackpad);
      final centre = tester.getCenter(find.byType(KSlider));
      await tester.sendEventToBinding(pointer.panZoomStart(centre));
      for (var i = 1; i <= 8; i++) {
        await tester.sendEventToBinding(
          pointer.panZoomUpdate(centre, pan: Offset(0, -25.0 * i)),
        );
        await tester.pump();
      }
      await tester.sendEventToBinding(pointer.panZoomEnd());
      await tester.pump();
      expect(controller.offset, greaterThan(0));
      expect(log.committed, isEmpty);
      await _wheel(tester, -120);
      expect(log.committed, isNotEmpty);
    });
  });

  testWidgets('the hand cursor covers the whole press area', (tester) async {
    await _pump(tester, _Harness(log: _Log(), drag: KSliderDrag.exclusive));
    final region = find
        .descendant(
          of: find.byType(KSlider),
          matching: find.byType(MouseRegion),
        )
        .first;
    expect(tester.getSize(region).height, greaterThanOrEqualTo(48));
  });
}

Future<void> _openSheet(WidgetTester tester, _Log log) async {
  useWindow(tester, const Size(400, 800));
  await tester.pumpWidget(
    host(
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showKSheet<void>(
            context,
            alwaysBottom: true,
            builder: (_) => Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 60, child: Text('Sheet title')),
                  const SizedBox(height: 40),
                  _Harness(log: log, drag: KSliderDrag.exclusive),
                  const SizedBox(height: 120),
                ],
              ),
            ),
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}
