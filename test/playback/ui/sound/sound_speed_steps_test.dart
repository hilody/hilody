import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/ui/sound/sound_speed_section.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'sound_test_host.dart';

class _Host extends StatefulWidget {
  const _Host({required this.reports, this.start = 1});

  final List<double> reports;
  final double start;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  late double value = widget.start;

  @override
  Widget build(BuildContext context) => SoundSpeedSection(
    value: value,
    onChanged: (v) {
      widget.reports.add(v);
      setState(() => value = v);
    },
  );
}

Finder _step(String tooltip) =>
    find.byWidgetPredicate((w) => w is KIconButton && w.tooltip == tooltip);

Finder _field(String text) =>
    find.bySemanticsLabel('Speed $text, tap to type a number');

void main() {
  late List<double> reports;
  setUp(() => reports = []);

  Future<void> pumpSteps(WidgetTester tester, {double start = 1}) =>
      pumpPlain(tester, _Host(reports: reports, start: start));

  testWidgets('one tap on + is one step, applied at once', (tester) async {
    await pumpSteps(tester);
    await tester.tap(find.byType(KHoldRepeat).last);
    await tester.pump();
    expect(reports, [1.05]);
    await tester.tap(find.byType(KHoldRepeat).first);
    await tester.pump();
    expect(reports, [1.05, 1.0]);
    expect(_step('Slower by 0.05'), findsOneWidget);
  });

  testWidgets(
    'held: after 400 ms a step every 100 ms, applied once on release',
    (tester) async {
      await pumpSteps(tester);
      final g = await tester.startGesture(
        tester.getCenter(find.byType(KHoldRepeat).last),
      );
      await tester.pump(const Duration(milliseconds: 399));
      expect(_field('1.00×'), findsOneWidget, reason: 'a press is no step yet');
      await tester.pump(const Duration(milliseconds: 2));
      expect(_field('1.05×'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 300));
      expect(_field('1.20×'), findsOneWidget, reason: 'the number follows');
      expect(
        sliderOf(tester).value,
        closeTo(1.2, 1e-9),
        reason: 'and the slider',
      );
      expect(reports, isEmpty, reason: 'nothing applied while held');
      await g.up();
      await tester.pump();
      expect(reports, [1.2]);
      await tester.pump(const Duration(seconds: 2));
      expect(reports, [1.2], reason: 'no timer left');
    },
  );

  testWidgets('a second finger on the held button changes nothing', (
    tester,
  ) async {
    await pumpSteps(tester);
    final plus = tester.getCenter(find.byType(KHoldRepeat).last);
    final first = await tester.startGesture(plus, pointer: 1);
    await tester.pump(const Duration(milliseconds: 600));
    expect(_field('1.15×'), findsOneWidget);
    final second = await tester.startGesture(plus, pointer: 2);
    await tester.pump(const Duration(milliseconds: 50));
    await second.up();
    await tester.pump();
    expect(_field('1.15×'), findsOneWidget, reason: 'no extra step');
    expect(reports, isEmpty, reason: 'nothing applied while still held');
    await tester.pump(const Duration(milliseconds: 100));
    expect(_field('1.20×'), findsOneWidget, reason: 'the hold goes on');
    await first.up();
    await tester.pump();
    expect(reports, [1.2], reason: 'applied once, on the first finger');
    await tester.pump(const Duration(seconds: 1));
    expect(reports, [1.2]);
  });

  testWidgets('a drag that starts on the button changes nothing', (
    tester,
  ) async {
    await pumpSteps(tester);
    final g = await tester.startGesture(
      tester.getCenter(find.byType(KHoldRepeat).last),
    );
    await g.moveBy(const Offset(0, 90));
    await tester.pump(const Duration(seconds: 1));
    await g.up();
    await tester.pump();
    expect(reports, isEmpty);
    expect(_field('1.00×'), findsOneWidget);
  });

  testWidgets('the button keeps its tooltip off while held', (tester) async {
    await pumpSteps(tester);
    final g = await tester.startGesture(
      tester.getCenter(find.byType(KHoldRepeat).last),
    );
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Faster by 0.05'), findsNothing);
    await g.up();
    await tester.pump();
  });

  testWidgets('sliding the finger off the button and lifting applies once', (
    tester,
  ) async {
    await pumpSteps(tester);
    final g = await tester.startGesture(
      tester.getCenter(find.byType(KHoldRepeat).last),
    );
    await tester.pump(const Duration(milliseconds: 600));
    await g.moveBy(const Offset(-200, 300));
    await tester.pump(const Duration(milliseconds: 200));
    await g.up();
    await tester.pump();
    expect(reports, hasLength(1));
    expect(reports.single, greaterThan(1.1));
  });

  testWidgets('a cancelled pointer applies what was reached, once', (
    tester,
  ) async {
    await pumpSteps(tester);
    final g = await tester.startGesture(
      tester.getCenter(find.byType(KHoldRepeat).first),
    );
    await tester.pump(const Duration(milliseconds: 500));
    await g.cancel();
    await tester.pump();
    expect(reports, hasLength(1));
    expect(reports.single, lessThan(1));
  });

  testWidgets('leaving the screen while held applies once, no timer left', (
    tester,
  ) async {
    await pumpSteps(tester);
    await tester.startGesture(tester.getCenter(find.byType(KHoldRepeat).last));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpWidget(const SizedBox());
    expect(reports, hasLength(1));
    await tester.pump(const Duration(seconds: 2));
    expect(reports, hasLength(1));
  });

  testWidgets('reaching the bound while held: dimmed, value kept, one report', (
    tester,
  ) async {
    await pumpSteps(tester, start: 1.9);
    final g = await tester.startGesture(
      tester.getCenter(find.byType(KHoldRepeat).last),
    );
    await tester.pump(const Duration(milliseconds: 1500));
    expect(
      tester.widget<KIconButton>(_step('Faster by 0.05')).onPressed,
      isNull,
    );
    await g.up();
    await tester.pump();
    expect(reports, [2.0]);
  });

  testWidgets('a focused button that reaches its bound hands focus on', (
    tester,
  ) async {
    await pumpSteps(tester, start: 1.95);
    final plus = tester.widget<KIconButton>(_step('Faster by 0.05'));
    plus.focusNode!.requestFocus();
    await tester.pump();
    expect(plus.focusNode!.hasFocus, isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(reports, [2.0], reason: 'Enter is one step');
    final minus = tester.widget<KIconButton>(_step('Slower by 0.05'));
    expect(minus.focusNode!.hasFocus, isTrue);
    expect(FocusManager.instance.primaryFocus, isNotNull);
  });

  testWidgets('Space on a focused − is one step', (tester) async {
    await pumpSteps(tester);
    tester
        .widget<KIconButton>(_step('Slower by 0.05'))
        .focusNode!
        .requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.space);
    await tester.pump();
    expect(reports, [0.95]);
  });

  testWidgets('at the lower bound − is off, the other bound too', (
    tester,
  ) async {
    await pumpSteps(tester, start: 0.5);
    await tester.tap(find.byType(KHoldRepeat).first);
    await tester.pump();
    expect(reports, isEmpty);
    final size = tester.getSize(_step('Slower by 0.05'));
    expect(size, const Size(48, 48), reason: 'touch area');
  });
}
