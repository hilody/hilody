import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:hilody_ui/src/widgets/floating_pill/k_floating_pill_face.dart';
import 'package:material_ui/material_ui.dart';

const _area = Size(400, 800);

class _Log {
  final events = <String>[];
  (KPillSide, double)? placed;
  int coverBuilds = 0;
  int actionBuilds = 0;
}

class _Setup {
  KPillSide side = KPillSide.right;
  double height = 400;
  Duration? hideAfter;
  int actions = 2;
  bool hidden = false;
  MediaQueryData Function(MediaQueryData)? media;
  Brightness brightness = Brightness.light;
}

Future<_Log> _pump(
  WidgetTester tester, [
  _Setup? setup,
  _Log? into,
  Widget? below,
]) async {
  final s = setup ?? _Setup();
  final log = into ?? _Log();
  tester.view
    ..physicalSize = _area
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final cover = Builder(
    builder: (_) {
      log.coverBuilds++;
      return const ColoredBox(color: Color(0xFF00FF00));
    },
  );
  final actions = [
    for (var i = 0; i < s.actions; i++)
      Builder(
        builder: (_) {
          log.actionBuilds++;
          return KIconButton(
            icon: KIcons.close,
            tooltip: 'b$i',
            onPressed: () => log.events.add('b$i'),
          );
        },
      ),
  ];
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(brightness: s.brightness),
      builder: (context, child) => MediaQuery(
        data: s.media?.call(MediaQuery.of(context)) ?? MediaQuery.of(context),
        child: child!,
      ),
      home: Stack(
        children: [
          ?below,
          Positioned.fill(
            child: KFloatingPill(
              cover: cover,
              actions: actions,
              side: s.side,
              height: s.height,
              hideAfter: s.hideAfter,
              hiddenOpacity: 0.6,
              hidden: s.hidden,
              onPlaced: (side, y) => log.placed = (side, y),
              onCoverTap: () => log.events.add('tap'),
              onCoverHold: () => log.events.add('hold'),
              semanticLabel: 'Player',
              coverLabel: 'Open',
              coverHoldLabel: 'Change style',
              tuckedLabel: 'Show',
            ),
          ),
        ],
      ),
    ),
  );
  return log;
}

final _face = find.byType(KPillFace);
Rect _pill(WidgetTester tester) => tester.getRect(_face);

/// The cover's centre, or the centre of button [button].
Offset _spot(WidgetTester tester, [int? button]) =>
    _pill(tester).topLeft +
    Offset(button == null ? 28 : 56 + 24 + 48.0 * button, 28);

/// Drags by [total] in [steps] moves [every] apart and lifts [rest] later.
Future<void> _drag(
  WidgetTester tester,
  Offset from,
  Offset total, {
  int steps = 4,
  Duration every = const Duration(milliseconds: 16),
  Duration rest = Duration.zero,
}) async {
  final gesture = await tester.startGesture(from);
  var at = Duration.zero;
  for (var i = 0; i < steps; i++) {
    at += every;
    await gesture.moveBy(total / steps.toDouble(), timeStamp: at);
  }
  await gesture.up(timeStamp: at + rest);
  await tester.pumpAndSettle();
}

/// A drag whose finger stood still before lifting.
Future<void> _place(WidgetTester tester, Offset from, Offset total) =>
    _drag(tester, from, total, rest: const Duration(milliseconds: 200));

/// Nearly there, as the spring stops within its tolerance.
Matcher _near(double value) => closeTo(value, 0.5);

Future<void> _wait(WidgetTester tester, int seconds) async {
  await tester.pump(Duration(seconds: seconds));
  await tester.pumpAndSettle();
}

double _opacity(WidgetTester tester) => tester
    .widget<AnimatedOpacity>(
      find.ancestor(of: _face, matching: find.byType(AnimatedOpacity)),
    )
    .opacity;

void main() {
  testWidgets('rests at the remembered edge, 56 high and as wide as its '
      'buttons', (tester) async {
    await _pump(tester);
    expect(_pill(tester), const Rect.fromLTWH(228, 400, 156, 56));
    await _pump(tester, _Setup()..side = KPillSide.left);
    await tester.pumpAndSettle();
    expect(_pill(tester).left, _near(16));
  });

  testWidgets('stays under the finger, the first 8 dp included', (
    tester,
  ) async {
    await _pump(tester);
    final gesture = await tester.startGesture(_spot(tester));
    await gesture.moveBy(const Offset(-7, 0));
    await tester.pump();
    expect(_pill(tester).left, 228);
    await gesture.moveBy(const Offset(-3, 0));
    await tester.pump();
    expect(_pill(tester).left, 218);
    await gesture.moveBy(const Offset(-20, -40));
    await tester.pump();
    expect(_pill(tester).topLeft, const Offset(198, 360));
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a throw from mid screen reaches the other edge and does not '
      'tuck', (tester) async {
    final log = await _pump(tester);
    await _drag(tester, _spot(tester), const Offset(-200, 0));
    expect(_pill(tester).left, _near(16));
    expect(_pill(tester).width, 156);
    expect(log.placed, (KPillSide.left, 400.0));
  });

  testWidgets('a flick at its own edge tucks it, on either side', (
    tester,
  ) async {
    final log = await _pump(tester);
    await _drag(tester, _spot(tester), const Offset(20, 0), steps: 2);
    expect(_pill(tester).left, _near(372));
    expect(_pill(tester).width, _near(56));
    expect(log.placed?.$1, KPillSide.right);

    await _pump(tester, _Setup()..side = KPillSide.left, log);
    await tester.tapAt(const Offset(390, 428)); // wakes it, on the left now
    await tester.pumpAndSettle();
    expect(_pill(tester).left, _near(16));
    await _drag(tester, _spot(tester), const Offset(-20, 0), steps: 2);
    expect(_pill(tester).left, _near(-28));
  });

  testWidgets('a slow 20 dp push comes back, one of 30 tucks', (tester) async {
    await _pump(tester);
    await _place(tester, _spot(tester), const Offset(20, 0));
    expect(
      _pill(tester),
      rectMoreOrLessEquals(
        const Rect.fromLTWH(228, 400, 156, 56),
        epsilon: 0.5,
      ),
    );
    await _place(tester, _spot(tester), const Offset(30, 0));
    expect(_pill(tester).left, _near(372));
  });

  testWidgets('tucked and dragged along the edge, it moves and stays tucked', (
    tester,
  ) async {
    final log = await _pump(tester);
    await _place(tester, _spot(tester), const Offset(30, 0));
    await _place(tester, const Offset(385, 428), const Offset(0, -200));
    expect(_pill(tester).left, _near(372));
    expect(_pill(tester).top, _near(200));
    expect(_pill(tester).width, _near(56));
    expect(log.placed, (KPillSide.right, 200.0));
  });

  testWidgets('tucked: faint, 48 of it can be tapped, a tap only brings it '
      'back', (tester) async {
    final log = await _pump(tester);
    await _place(tester, _spot(tester), const Offset(30, 0));
    expect(_opacity(tester), 0.6);
    expect(find.semantics.byLabel('Show'), findsOne);
    expect(find.semantics.byLabel('b0'), findsNothing);
    // 353 is 19 left of the drawn half, inside the 48 dp of touch.
    await tester.tapAt(const Offset(353, 428));
    await tester.pumpAndSettle();
    expect(log.events, isEmpty);
    expect(_pill(tester).left, _near(228));
    expect(_opacity(tester), 1);
  });

  testWidgets('tucks by itself after the quiet time, counted anew after a '
      'touch', (tester) async {
    await _pump(tester, _Setup()..hideAfter = const Duration(seconds: 3));
    await _wait(tester, 2);
    await tester.tapAt(_spot(tester, 0));
    await _wait(tester, 2);
    expect(_pill(tester).left, _near(228));
    await _wait(tester, 1);
    expect(_pill(tester).left, _near(372));
  });

  testWidgets('does not tuck while a finger is on it', (tester) async {
    await _pump(tester, _Setup()..hideAfter = const Duration(seconds: 3));
    final gesture = await tester.startGesture(_spot(tester, 0));
    await _wait(tester, 10);
    expect(_pill(tester).width, 156);
    await gesture.up();
    await _wait(tester, 3);
    expect(_pill(tester).width, _near(56));
  });

  testWidgets('does not tuck under a screen reader or keyboard focus', (
    tester,
  ) async {
    await _pump(
      tester,
      _Setup()
        ..hideAfter = const Duration(seconds: 3)
        ..media = (m) => m.copyWith(accessibleNavigation: true),
    );
    await _wait(tester, 10);
    expect(_pill(tester).width, 156);

    await _pump(tester, _Setup()..hideAfter = const Duration(seconds: 3));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await _wait(tester, 10);
    expect(_pill(tester).width, 156);
  });

  testWidgets('a hold on the cover calls the hold, and the lift is no tap', (
    tester,
  ) async {
    final log = await _pump(tester);
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    final gesture = await tester.startGesture(_spot(tester));
    await gesture.moveBy(const Offset(5, 0));
    await tester.pump(const Duration(milliseconds: 500));
    expect(log.events, ['hold']);
    expect(haptics, ['HapticFeedbackType.selectionClick']);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(log.events, ['hold']);
    await tester.tapAt(_spot(tester));
    expect(log.events, ['hold', 'tap']);
  });

  testWidgets('a button fires for a tap and never for a drag that started on '
      'it', (tester) async {
    final log = await _pump(tester);
    for (var i = 0; i < 2; i++) {
      await tester.tapAt(_spot(tester, i));
      await tester.pumpAndSettle();
      expect(log.events, ['b$i']);
      log.events.clear();
      // Past the drag slop, short of the button's own tap slop.
      final before = _pill(tester).top;
      await _place(tester, _spot(tester, i), const Offset(0, -12));
      expect(log.events, isEmpty);
      expect(_pill(tester).top, _near(before - 12));
    }
  });

  testWidgets('a second finger does nothing', (tester) async {
    final log = await _pump(tester);
    final first = await tester.startGesture(_spot(tester), pointer: 1);
    final second = await tester.startGesture(_spot(tester, 0), pointer: 2);
    await second.up();
    await first.moveBy(const Offset(0, -100));
    await first.up();
    await tester.pumpAndSettle();
    expect(log.events, isEmpty);
    expect(_pill(tester).top, _near(300));
  });

  testWidgets('a cancelled drag goes back', (tester) async {
    final log = await _pump(tester);
    final gesture = await tester.startGesture(_spot(tester));
    await gesture.moveBy(const Offset(-100, -100));
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(_pill(tester).topLeft.dx, _near(228));
    expect(_pill(tester).topLeft.dy, _near(400));
    expect(log.placed, isNull);
  });

  testWidgets('can be caught while it slides', (tester) async {
    await _pump(tester);
    final gesture = await tester.startGesture(_spot(tester));
    await gesture.moveBy(const Offset(-200, 0));
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 16));
    await tester.pump(const Duration(milliseconds: 60));
    final caught = _pill(tester).topLeft;
    expect(caught.dx, greaterThan(16));
    final again = await tester.startGesture(_spot(tester));
    await tester.pump(const Duration(milliseconds: 200));
    expect(_pill(tester).topLeft, caught);
    await again.up();
    await tester.pumpAndSettle();
  });

  testWidgets('leaves a drag from the system gesture edge alone, not a tap', (
    tester,
  ) async {
    final log = await _pump(
      tester,
      _Setup()
        ..media = (m) => m.copyWith(
          systemGestureInsets: const EdgeInsets.symmetric(horizontal: 30),
        ),
    );
    await _place(tester, const Offset(380, 428), const Offset(-100, -100));
    expect(_pill(tester).topLeft, const Offset(228, 400));
    await tester.tapAt(const Offset(372, 428));
    await tester.pumpAndSettle();
    expect(log.events, ['b1']);
  });

  testWidgets('arrows move it and Shift+F10 is the hold', (tester) async {
    final log = await _pump(tester);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowLeft);
    await tester.pumpAndSettle();
    expect(_pill(tester).left, _near(16));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pumpAndSettle();
    expect(log.placed, (KPillSide.left, 432.0));
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowRight);
    await tester.pumpAndSettle();
    expect(log.placed, (KPillSide.right, 400.0));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.f10);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(log.events, ['hold', 'tap']);
  });

  testWidgets('is read as a group with a named cover and its second action', (
    tester,
  ) async {
    await _pump(tester);
    expect(find.semantics.byLabel('Player'), findsOne);
    final cover = tester.getSemantics(find.bySemanticsLabel('Open'));
    final ids = cover.getSemanticsData().customSemanticsActionIds!;
    expect(ids.map((id) => CustomSemanticsAction.getAction(id)!.label), [
      'Change style',
    ]);
  });

  testWidgets('grows towards the middle, its outer edge still', (tester) async {
    for (final side in KPillSide.values) {
      final setup = _Setup()..side = side;
      final log = await _pump(tester, setup);
      await tester.pumpAndSettle();
      double outer() =>
          side == KPillSide.left ? _pill(tester).left : _pill(tester).right;
      final before = outer();
      await _pump(tester, setup..actions = 4, log);
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 50));
      expect(_pill(tester).width, inExclusiveRange(156, 252));
      expect(outer(), _near(before));
      await tester.pumpAndSettle();
      expect(_pill(tester).width, _near(252));
    }
  });

  testWidgets('with animations off it is there at once', (tester) async {
    await _pump(
      tester,
      _Setup()..media = (m) => m.copyWith(disableAnimations: true),
    );
    final gesture = await tester.startGesture(_spot(tester));
    await gesture.moveBy(const Offset(-200, 0));
    await gesture.up();
    await tester.pump();
    expect(_pill(tester).left, 16);
    expect(tester.hasRunningAnimations, false);
  });

  testWidgets('hidden, it is laid out but out of reach', (tester) async {
    final setup = _Setup()..hideAfter = const Duration(seconds: 3);
    final log = await _pump(tester, setup);
    await _pump(tester, setup..hidden = true, log);
    await _wait(tester, 10);
    expect(_pill(tester), const Rect.fromLTWH(228, 400, 156, 56));
    expect(_opacity(tester), 0);
    expect(find.semantics.byLabel('Open'), findsNothing);
    await tester.tapAt(const Offset(256, 428));
    await tester.tapAt(const Offset(308, 428));
    expect(log.events, isEmpty);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(log.events, isEmpty);
  });

  testWidgets('hidden in mid drag, it drops the drag and goes back', (
    tester,
  ) async {
    final setup = _Setup();
    final log = await _pump(tester, setup);
    final gesture = await tester.startGesture(_spot(tester));
    await gesture.moveBy(const Offset(-100, -100));
    await _pump(tester, setup..hidden = true, log);
    await gesture.moveBy(const Offset(-50, -50));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(_pill(tester).topLeft.dx, _near(228));
    expect(_pill(tester).topLeft.dy, _near(400));
    expect(log.placed, isNull);
  });

  testWidgets('a touch on it does not take the focus from a text field', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await _pump(
      tester,
      null,
      null,
      Align(
        alignment: Alignment.topCenter,
        child: Material(
          child: TextField(
            focusNode: focus,
            autofocus: true,
            onTapOutside: (_) => focus.unfocus(),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(focus.hasFocus, true);
    await tester.tapAt(_spot(tester));
    await _place(tester, _spot(tester, 0), const Offset(0, -40));
    expect(focus.hasFocus, true);
  });

  testWidgets('holds its size with 200 % text, light and dark', (tester) async {
    for (final brightness in Brightness.values) {
      await _pump(
        tester,
        _Setup()
          ..brightness = brightness
          ..actions = 4
          ..media = (m) => m.copyWith(textScaler: const TextScaler.linear(2)),
      );
      await tester.pumpAndSettle();
      expect(_pill(tester).size, const Size(252, 56));
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a drag builds neither the cover nor the buttons again', (
    tester,
  ) async {
    final log = await _pump(tester);
    final before = (log.coverBuilds, log.actionBuilds);
    await _drag(tester, _spot(tester), const Offset(-200, -100), steps: 10);
    expect((log.coverBuilds, log.actionBuilds), before);
  });
}
