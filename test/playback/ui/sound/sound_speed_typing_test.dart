import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/ui/sound/sound_heading.dart';
import 'package:hilody/src/playback/ui/sound/sound_speed_field.dart';
import 'package:hilody/src/playback/ui/sound/sound_speed_section.dart';
import 'package:hilody_ui/hilody_ui.dart';

import 'sound_test_host.dart';

class _Host extends StatefulWidget {
  const _Host({required this.reports, this.locked});

  final List<double> reports;
  final String? locked;

  @override
  State<_Host> createState() => _HostState();
}

class _HostState extends State<_Host> {
  double value = 1.25;

  @override
  Widget build(BuildContext context) => SoundSpeedSection(
    value: value,
    lockedReason: widget.locked,
    onChanged: (v) {
      widget.reports.add(v);
      setState(() => value = v);
    },
  );
}

void main() {
  late List<double> reports;
  setUp(() => reports = []);

  Future<void> pumpTyping(WidgetTester tester, {String? locked}) =>
      pumpPlain(tester, _Host(reports: reports, locked: locked));

  Future<void> startTyping(WidgetTester tester) async {
    await tester.tap(find.text('1.25×').first);
    await tester.pump();
    await tester.pump();
  }

  String typed(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).controller!.text;

  testWidgets('a tap types in place: number selected, no ×, decimal keyboard', (
    tester,
  ) async {
    await pumpTyping(tester);
    await startTyping(tester);
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, '1.25');
    expect(
      field.controller!.selection,
      const TextSelection(baseOffset: 0, extentOffset: 4),
    );
    expect(
      field.keyboardType,
      const TextInputType.numberWithOptions(decimal: true),
    );
    expect(field.textInputAction, TextInputAction.done);
    expect(find.bySemanticsLabel('Speed, from 0.5 to 2'), findsOneWidget);
  });

  for (final (input, want) in [
    ('1.37', 1.35),
    ('1,6', 1.6),
    ('３', 2.0),
    ('0.1', 0.5),
    ('9', 2.0),
    ('2.00', 2.0),
  ]) {
    testWidgets('Enter sets "$input" to $want', (tester) async {
      await pumpTyping(tester);
      await startTyping(tester);
      await tester.enterText(find.byType(TextField), input);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(reports, [want]);
      expect(find.byType(TextField), findsNothing);
    });
  }

  testWidgets('at most four characters, one separator, no ×', (tester) async {
    await pumpTyping(tester);
    await startTyping(tester);
    await tester.enterText(find.byType(TextField), '1.2345');
    expect(typed(tester), '1.23');
    await tester.enterText(find.byType(TextField), '1.2.3×');
    expect(typed(tester), '1.23');
    await tester.enterText(find.byType(TextField), '1×');
    expect(typed(tester), '1');
  });

  for (final input in ['', 'abc', '.']) {
    testWidgets('"$input" keeps the old speed', (tester) async {
      await pumpTyping(tester);
      await startTyping(tester);
      await tester.enterText(find.byType(TextField), input);
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(reports, isEmpty);
      expect(find.text('1.25×'), findsWidgets);
      expect(find.byType(TextField), findsNothing);
    });
  }

  testWidgets('Esc keeps the old speed and only ends the typing', (
    tester,
  ) async {
    await pumpTyping(tester);
    await startTyping(tester);
    await tester.enterText(find.byType(TextField), '1.8');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(reports, isEmpty);
    expect(find.byType(TextField), findsNothing);
    expect(find.text('1.25×'), findsWidgets);
  });

  testWidgets('a tap outside sets the number', (tester) async {
    await pumpTyping(tester);
    await startTyping(tester);
    await tester.enterText(find.byType(TextField), '1.5');
    await tester.tapAt(const Offset(5, 700));
    await tester.pump();
    expect(reports, [1.5]);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a chip while typing ends the typing first and wins', (
    tester,
  ) async {
    await pumpTyping(tester);
    await startTyping(tester);
    await tester.enterText(find.byType(TextField), '1.8');
    await tester.tap(find.widgetWithText(KChip, '0.75'));
    await tester.pump();
    expect(reports, [1.8, 0.75]);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a drag of the slider while typing ends the typing first', (
    tester,
  ) async {
    await pumpTyping(tester);
    await startTyping(tester);
    await tester.enterText(find.byType(TextField), '1.8');
    final box = tester.getRect(find.byType(KSlider));
    await tester.tapAt(Offset(box.right - 1, box.center.dy));
    await tester.pump();
    expect(reports, [1.8, 2.0]);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('a button while typing ends the typing first and wins', (
    tester,
  ) async {
    await pumpTyping(tester);
    await startTyping(tester);
    await tester.enterText(find.byType(TextField), '1.8');
    await tester.tap(find.byType(KHoldRepeat).last);
    await tester.pump();
    expect(reports, [1.8, 1.85]);
  });

  testWidgets(
    'locked: plain text, nothing to tap, controls off, reason shown',
    (tester) async {
      await pumpTyping(tester, locked: 'No speed on live radio.');
      expect(find.text('1.00×'), findsWidgets);
      expect(find.text('No speed on live radio.'), findsOneWidget);
      await tester.tap(find.text('1.00×').first, warnIfMissed: false);
      await tester.pump();
      expect(find.byType(TextField), findsNothing);
      expect(sliderOf(tester).onChanged, isNull);
      for (final b in tester.widgetList<KIconButton>(
        find.byType(KIconButton),
      )) {
        expect(b.onPressed, isNull);
      }
      for (final c in tester.widgetList<KChip>(find.byType(KChip))) {
        expect(c.enabled, isFalse);
        expect(c.selected, isFalse);
      }
      await tester.tap(find.byType(KChip).first, warnIfMissed: false);
      expect(reports, isEmpty);
    },
  );

  testWidgets(
    'digits of another script under composition still set the speed',
    (tester) async {
      await pumpTyping(tester);
      await startTyping(tester);
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: '１.５',
          selection: TextSelection.collapsed(offset: 3),
          composing: TextRange(start: 0, end: 3),
        ),
      );
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(reports, [1.5]);
    },
  );

  testWidgets('the value field has one tap handler and no extra ink', (
    tester,
  ) async {
    await pumpTyping(tester);
    final field = find.bySemanticsLabel('Speed 1.25×, tap to type a number');
    expect(field, findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(SoundSpeedField),
        matching: find.byType(InkWell),
      ),
      findsNothing,
    );
    expect(
      find.descendant(
        of: find.byType(SoundSpeedField),
        matching: find.byType(GestureDetector),
      ),
      findsOneWidget,
    );
  });

  testWidgets('no gap between the 48 high field and the slider row', (
    tester,
  ) async {
    await pumpTyping(tester);
    final heading = tester.getRect(find.byType(SoundHeading).first);
    final row = tester.getRect(find.byType(KHoldRepeat).first);
    expect(row.top, heading.bottom);
  });

  for (final scale in [1.0, 2.0]) {
    testWidgets('the heading and the field keep their size and place in '
        'every state, text ×$scale', (tester) async {
      Future<(Rect, Rect, Size)> measure(String? locked) async {
        await pumpPlain(
          tester,
          _Host(reports: reports, locked: locked),
          textScale: scale,
        );
        return (
          tester.getRect(find.byType(SoundHeading).first),
          tester.getRect(find.byType(SoundSpeedField)),
          tester.getSize(find.byType(SoundSpeedSection)),
        );
      }

      final (headingShown, fieldShown, sectionShown) = await measure(null);
      await startTyping(tester);
      expect(find.byType(TextField), findsOneWidget);
      final headingTyping = tester.getRect(find.byType(SoundHeading).first);
      final fieldTyping = tester.getRect(find.byType(SoundSpeedField));
      expect(headingTyping, headingShown, reason: 'heading while typing');
      expect(fieldTyping.top, fieldShown.top);
      expect(fieldTyping.height, fieldShown.height);
      expect(fieldTyping.right, fieldShown.right);
      expect(fieldTyping.width, closeTo(fieldShown.width, 0.5));
      expect(tester.getSize(find.byType(SoundSpeedSection)), sectionShown);
      final (headingLocked, fieldLocked, sectionLocked) = await measure('busy');
      expect(headingLocked.height, headingShown.height);
      expect(fieldLocked.height, fieldShown.height);
      expect(fieldLocked.right, fieldShown.right);
      expect(fieldLocked.width, closeTo(fieldShown.width, 0.5));
      // (The locked section adds its reason line below the heading.)
      expect(sectionLocked.height, greaterThanOrEqualTo(sectionShown.height));
      expect(fieldShown.height, 48);
      expect(fieldShown.width, greaterThanOrEqualTo(64));
    });
  }
}
