import 'dart:io';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/sleep_timer_state.dart';
import 'package:hilody/src/playback/ui/sleep_timer/sleep_timer_clock_builder.dart';
import 'package:hilody/src/playback/ui/sleep_timer/sleep_timer_draft.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'sleep_timer_modal_host.dart';

const _desktop = Size(1300, 800);

Finder get _field => find.byType(TextField);
String get _fieldText =>
    (_field.evaluate().single.widget as TextField).controller!.text;
Finder get _start => find.widgetWithText(KModalButton, 'Bắt đầu');
bool _startOff(WidgetTester tester) =>
    tester.widget<KModalButton>(_start).onPressed == null;
Finder _step(IconData icon) =>
    find.byWidgetPredicate((w) => w is KStepButton && w.icon == icon);

/// The wall clock of the screen, moved by the test.
late DateTime _now;

Future<SleepModalHost> _open(
  WidgetTester tester, {
  DateTime? now,
  Size size = const Size(400, 800),
  double textScale = 1,
}) async {
  _now = now ?? DateTime(2026, 3, 10, 22, 55);
  final host = await pumpSleepModal(
    tester,
    size: size,
    textScale: textScale,
    overrides: [sleepTimerWallClockProvider.overrideWithValue(() => _now)],
  );
  await openSleepModal(tester);
  await tapVisible(tester, find.text('Vào lúc…'));
  return host;
}

Future<void> _type(WidgetTester tester, String text) async {
  await tester.enterText(_field, text);
  await tester.pumpAndSettle();
}

TextEditingValue _value() =>
    (_field.evaluate().single.widget as TextField).controller!.value;

/// Puts the caret before [offset] of the text, as a tap there does.
Future<void> _caret(WidgetTester tester, int offset) async {
  await tester.showKeyboard(_field);
  (_field.evaluate().single.widget as TextField).controller!.selection =
      TextSelection.collapsed(offset: offset);
  await tester.pump();
}

/// Presses the keys of [keys] one by one; `<` is backspace.
Future<void> _press(WidgetTester tester, String keys) async {
  for (final key in keys.split('')) {
    final v = _value();
    final sel = v.selection;
    final from = key == '<' && sel.isCollapsed ? sel.start - 1 : sel.start;
    if (from < 0) continue;
    final typed = key == '<' ? '' : key;
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: v.text.replaceRange(from, sel.end, typed),
        selection: TextSelection.collapsed(offset: from + typed.length),
      ),
    );
    await tester.pump();
  }
}

/// What the keyboard sends, without a frame after it.
void _send(String text, {bool composing = false}) =>
    TestWidgetsFlutterBinding.instance.testTextInput.updateEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
        composing: composing
            ? TextRange(start: 0, end: text.length)
            : TextRange.empty,
      ),
    );

Future<void> _enter(WidgetTester tester) async {
  await tester.testTextInput.receiveAction(TextInputAction.done);
  await tester.pumpAndSettle();
}

Future<void> _leave(WidgetTester tester) async {
  FocusManager.instance.primaryFocus?.unfocus();
  await tester.pumpAndSettle();
}

void main() {
  // The real font: the test font's one width per character would not tell
  // whether "23:30" fits.
  setUpAll(() async {
    final loader = FontLoader('Nunito');
    for (final f in ['Regular', 'Medium', 'Bold']) {
      final bytes = File('assets/fonts/Nunito-$f.ttf').readAsBytesSync();
      loader.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await loader.load();
  });

  testWidgets('opens on the default time with its day, time left and chips', (
    tester,
  ) async {
    await _open(tester);
    expect(_fieldText, '23:30');
    expect(find.text('hôm nay'), findsOneWidget);
    expect(find.text('Còn 35 phút'), findsOneWidget);
    for (final c in ['23:30', '00:00', '00:30', '01:00', '01:30']) {
      expect(find.widgetWithText(KChip, c), findsOneWidget);
    }
    expect(
      tester.getSemantics(holding(KChip, '23:30')),
      isSemantics(isSelected: true),
    );
  });

  testWidgets('a chip sets the time, after midnight it is tomorrow', (
    tester,
  ) async {
    await _open(tester);
    await tapVisible(tester, find.widgetWithText(KChip, '00:30'));
    expect(_fieldText, '00:30');
    expect(find.text('ngày mai'), findsOneWidget);
    expect(find.text('Còn 1 giờ 35 phút'), findsOneWidget);
  });

  testWidgets('− and + go to the multiples of 5 minutes', (tester) async {
    await _open(tester);
    await _type(tester, '2332');
    await tapVisible(tester, _step(KIcons.add));
    expect(_fieldText, '23:35');
    await tapVisible(tester, _step(KIcons.remove));
    expect(_fieldText, '23:30');
  });

  testWidgets('typed digits become a time, in any script', (tester) async {
    await _open(tester);
    await _type(tester, '0145');
    expect(_fieldText, '01:45');
    await _type(tester, '２３１５');
    expect(_fieldText, '23:15');
    expect(find.text('Còn 20 phút'), findsOneWidget);
    await _type(tester, '23:40');
    expect(find.text('Còn 45 phút'), findsOneWidget);
    // Of a longer paste the first four digits are the time.
    await _type(tester, '23:15:59');
    expect(_fieldText, '23:15');
  });

  for (final caret in [0, 1, 2, 3, 4, 5]) {
    testWidgets('four digits typed with the caret at $caret are the time', (
      tester,
    ) async {
      final host = await _open(tester);
      await _caret(tester, caret);
      await _press(tester, '0145');
      expect(_fieldText, '01:45');
      await _enter(tester);
      expect(host.timer.calls, ['startAt:1:45:0']);
    });
  }

  testWidgets('the hour alone can be changed', (tester) async {
    await _open(tester);
    await _caret(tester, 2);
    await _press(tester, '<<22');
    expect(_fieldText, '22:30');
    await _caret(tester, 5);
    await _press(tester, '<<45');
    expect(_fieldText, '22:45');
    // Backspace right after the colon steps over it, then deletes the hour.
    await _caret(tester, 3);
    await _press(tester, '<');
    expect(_value().selection.baseOffset, 2);
    await _press(tester, '<1');
    expect(_fieldText, '21:45');
  });

  for (final keys in [
    ...['2400', '2360', '<', '<<', '<<<', '<<<<'],
    ...['2', '21', '210', '<<4', '<<<30', '<0<'],
  ]) {
    for (final desktop in [false, true]) {
      testWidgets('"$keys" key by key is no time, desktop: $desktop', (
        tester,
      ) async {
        final host = await _open(
          tester,
          size: desktop ? _desktop : const Size(400, 800),
        );
        await _caret(tester, 5);
        await _press(tester, keys);
        expect(find.text('Còn 35 phút'), findsOneWidget);
        expect(_startOff(tester), isTrue);
        await _leave(tester);
        expect(_fieldText, '23:30');
        expect(_startOff(tester), isFalse);
        await _caret(tester, 5);
        await _press(tester, keys);
        await _enter(tester);
        // Enter only shows the time from before again; the next one starts it.
        expect(host.timer.calls, isEmpty);
        expect(_fieldText, '23:30');
        expect(_startOff(tester), isFalse);
        await tester.showKeyboard(_field);
        await _enter(tester);
        expect(host.timer.calls, ['startAt:23:30:0']);
      });
    }
  }

  testWidgets('a morning hour needs no zero, an hour alone can be typed over', (
    tester,
  ) async {
    await _open(tester);
    await _caret(tester, 5);
    await _press(tester, '930');
    expect(_fieldText, '09:30');
    expect(_startOff(tester), isFalse);
    // Only the hour selected.
    (_field.evaluate().single.widget as TextField).controller!.selection =
        const TextSelection(baseOffset: 0, extentOffset: 2);
    await _press(tester, '0');
    expect(_startOff(tester), isTrue);
    await _press(tester, '7');
    expect(_fieldText, '07:30');
  });

  testWidgets('Delete before the colon steps over it', (tester) async {
    await _open(tester);
    await _caret(tester, 2);
    tester.testTextInput.updateEditingValue(
      const TextEditingValue(
        text: '2330',
        selection: TextSelection.collapsed(offset: 2),
      ),
    );
    await tester.pump();
    expect(_fieldText, '23:30');
    expect(_value().selection.baseOffset, 3);
  });

  testWidgets('a button, a chip or coming back sets the time to return to', (
    tester,
  ) async {
    await _open(tester);
    await _caret(tester, 5);
    await _press(tester, '2400');
    // The chip of the time from before clears what was typed.
    await tapVisible(tester, find.widgetWithText(KChip, '23:30'));
    expect(_fieldText, '23:30');
    expect(_startOff(tester), isFalse);
    await tapVisible(tester, find.widgetWithText(KChip, '00:30'));
    await _caret(tester, 5);
    await _press(tester, '<');
    await _leave(tester);
    expect(_fieldText, '00:30');
    await _caret(tester, 5);
    await _press(tester, '0145');
    await _leave(tester);
    await _caret(tester, 5);
    await _press(tester, '<');
    await _leave(tester);
    expect(_fieldText, '01:45');
  });

  testWidgets('the time from before is not the number of another kind', (
    tester,
  ) async {
    await _open(tester, now: DateTime(2026, 3, 10, 23, 50));
    expect(_fieldText, '00:30');
    await tester.tap(find.text('Phút'));
    await tester.pumpAndSettle();
    await _type(tester, '30');
    await tester.tap(find.text('Vào lúc'));
    await tester.pumpAndSettle();
    await _caret(tester, 5);
    await _press(tester, '<');
    await _leave(tester);
    expect(_fieldText, '00:30');
  });

  testWidgets('a deletion adds no zero', (tester) async {
    await _open(tester);
    await _type(tester, '19');
    await _caret(tester, 1);
    await _press(tester, '<');
    expect(_fieldText, '9');
  });

  testWidgets('a whole time pasted over a part, or into one, is the time', (
    tester,
  ) async {
    await _open(tester);
    for (final (text, from, to) in [('2330', 3, 5), ('23', 2, 2)]) {
      await _type(tester, text);
      final old = _value().text;
      (_field.evaluate().single.widget as TextField).controller!.selection =
          TextSelection(baseOffset: from, extentOffset: to);
      await tester.pump();
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: old.replaceRange(from, to, '01:45'),
          selection: TextSelection.collapsed(offset: from + 5),
        ),
      );
      await tester.pump();
      expect(_fieldText, '01:45', reason: text);
      expect(_startOff(tester), isFalse);
    }
  });

  for (final leave in [_enter, _leave]) {
    testWidgets('left in the frame of a deletion, Start is on again, '
        '${leave == _enter ? 'Enter' : 'blur'}', (tester) async {
      final host = await _open(tester);
      await _caret(tester, 5);
      _send('23:3');
      await leave(tester);
      expect(_fieldText, '23:30');
      expect(_startOff(tester), isFalse);
      // Also when what is composed is the time from before.
      await _caret(tester, 5);
      await _press(tester, '<');
      _send('2330', composing: true);
      expect(host.timer.calls, isEmpty);
      await leave(tester);
      if (leave == _enter) {
        expect(host.timer.calls, ['startAt:23:30:0']);
      } else {
        expect(_fieldText, '23:30');
        expect(_startOff(tester), isFalse);
      }
    });
  }

  testWidgets('Start tapped in the frame of a deletion starts nothing', (
    tester,
  ) async {
    final host = await _open(tester);
    await tester.ensureVisible(_start);
    await _caret(tester, 5);
    _send('23:3');
    await tester.tap(_start);
    await tester.pumpAndSettle();
    expect(host.timer.calls, isEmpty);
  });

  testWidgets('digits an IME still composes count as they are shown', (
    tester,
  ) async {
    final host = await _open(tester);
    await _caret(tester, 5);
    _send('014', composing: true);
    await tester.pump();
    expect(_startOff(tester), isTrue);
    await tapVisible(tester, find.widgetWithText(KChip, '00:30'));
    expect(_fieldText, '00:30');
    expect(_startOff(tester), isFalse);
    _send('0145', composing: true);
    await tester.pump();
    await tapVisible(tester, _start);
    expect(host.timer.calls, ['startAt:1:45:0']);
  });

  testWidgets('digits an IME commits one by one start a new time', (
    tester,
  ) async {
    for (final caret in [0, 5]) {
      await _open(tester);
      await _caret(tester, caret);
      for (final c in ['0', '1', '4', '5']) {
        final v = _value();
        final at = v.selection.start;
        final text = v.text.replaceRange(at, at, c);
        final after = TextSelection.collapsed(offset: at + 1);
        tester.testTextInput.updateEditingValue(
          TextEditingValue(
            text: text,
            selection: after,
            composing: TextRange(start: at, end: at + 1),
          ),
        );
        await tester.pump();
        tester.testTextInput.updateEditingValue(
          TextEditingValue(text: text, selection: after),
        );
        await tester.pump();
      }
      expect(_fieldText, '01:45', reason: '$caret');
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('another kind keeps the keyboard', (tester) async {
    await _open(tester);
    await tester.showKeyboard(_field);
    for (final kind in ['Phút', 'Vào lúc', 'Số bài', 'Vào lúc']) {
      await tester.tap(find.text(kind));
      await tester.pumpAndSettle();
      expect(tester.testTextInput.isVisible, isTrue, reason: kind);
    }
  });

  testWidgets('desktop: a refused Enter keeps the focus, Esc closes', (
    tester,
  ) async {
    await _open(tester, size: _desktop);
    await _type(tester, '2100');
    await _enter(tester);
    expect(focusedWithin(tester, _field), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(_field, findsNothing);
  });

  testWidgets('refused by the player: the screen under it is unchanged', (
    tester,
  ) async {
    final host = await _open(tester);
    host.timer
      ..set(runningEndOf(SleepTimerMode.endOfTrack))
      ..refuse = true;
    await tester.pumpAndSettle();
    await tapVisible(tester, _start);
    expect(_field, findsOneWidget);
    expect(host.announced, isEmpty);
    await tapVisible(tester, find.widgetWithText(KModalButton, 'Huỷ'));
    expect(find.textContaining('Đang chạy'), findsOneWidget);
  });

  testWidgets('a ruler drag goes on as the minute turns', (tester) async {
    double drag(int step) => step * -20;
    Future<String> run({required bool turns}) async {
      await _open(tester);
      final g = await tester.startGesture(
        tester.getCenter(find.byType(KRuler)),
      );
      for (var i = 0; i < 10; i++) {
        await g.moveBy(Offset(drag(1), 0));
        await tester.pump(const Duration(milliseconds: 20));
        if (turns && i == 4) _now = _now.add(const Duration(minutes: 1));
      }
      await tester.pump(const Duration(seconds: 1));
      await g.up();
      await tester.pumpAndSettle();
      final text = _fieldText;
      await tester.pumpWidget(const SizedBox());
      return text;
    }

    final still = await run(turns: false);
    expect(still, isNot('23:30'));
    expect(await run(turns: true), still);
  });

  testWidgets('the clock goes on after a drag, also of a ruler that is gone', (
    tester,
  ) async {
    await _open(tester);
    await tester.drag(find.byType(KRuler), const Offset(-60, 0));
    await tester.pumpAndSettle();
    await _type(tester, '2330');
    _now = _now.add(const Duration(minutes: 5));
    await tester.pump(sleepTimerClockRefresh);
    expect(find.text('Còn 30 phút'), findsOneWidget);

    await tester.tap(find.text('Phút'));
    await tester.pumpAndSettle();
    await _type(tester, '37');
    await tester.tap(find.text('Vào lúc'));
    await tester.pumpAndSettle();
    final finger = await tester.startGesture(
      tester.getCenter(find.byType(KRuler)),
    );
    await finger.moveBy(const Offset(-40, 0));
    await tester.pump(const Duration(milliseconds: 20));
    await finger.moveBy(const Offset(-20, 0));
    await tester.pump(const Duration(milliseconds: 20));
    await tester.tap(find.text('Phút'), pointer: 9);
    await tester.pump(const Duration(milliseconds: 500));
    await finger.up();
    _now = _now.add(const Duration(minutes: 10));
    await tester.pump(sleepTimerClockRefresh);
    await tester.pumpAndSettle();
    expect(find.text('Dừng lúc 23:47'), findsOneWidget);
  });

  testWidgets('ruler labels are clock times every 15 minutes', (tester) async {
    await _open(tester);
    final ruler = tester.widget<KRuler>(find.byType(KRuler));
    expect(ruler.labelEvery, 15);
    expect(ruler.tickLabel!(1455), '00:15');
    ruler.onSubmit!();
    await tester.pumpAndSettle();
    expect(modalOpen, findsNothing);
  });

  testWidgets('a step button that turns off hands focus to its pair', (
    tester,
  ) async {
    await _open(tester, size: _desktop);
    for (final (typed, from, to) in [
      ('2305', KIcons.remove, KIcons.add),
      ('1050', KIcons.add, KIcons.remove),
    ]) {
      await _type(tester, typed);
      tester.widget<KStepButton>(_step(from)).focusNode!.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(focusedWithin(tester, _step(to)), isTrue, reason: typed);
    }
  });

  testWidgets('the time left is rounded up, 1 minute at least', (tester) async {
    await _open(tester, now: DateTime(2026, 3, 10, 22, 55, 30));
    expect(find.text('Còn 35 phút'), findsOneWidget);
    _now = DateTime(2026, 3, 10, 23, 29, 59, 500);
    await tester.pump(sleepTimerClockRefresh);
    expect(find.text('Còn 1 phút'), findsOneWidget);
  });

  testWidgets('a time that is none gives the last one back when left', (
    tester,
  ) async {
    for (final bad in ['9999', '2400', '', '5']) {
      await _open(tester);
      await _type(tester, bad);
      expect(find.text('Còn 35 phút'), findsOneWidget, reason: bad);
      await _leave(tester);
      expect(_fieldText, '23:30', reason: bad);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('Enter starts at the typed time and says it', (tester) async {
    final host = await _open(tester);
    await _type(tester, '2330');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(host.timer.calls, ['startAt:23:30:0']);
    expect(modalOpen, findsNothing);
    // 34:30 left, said rounded up as the pill shows it.
    expect(host.announced.single, 'Đã hẹn giờ ngủ 35 phút, dừng lúc 23:30');
  });

  testWidgets('past 12 hours: says why, Bắt đầu off, the time stays', (
    tester,
  ) async {
    final host = await _open(tester);
    await _type(tester, '2100');
    expect(
      find.text('Chỉ hẹn được trong 12 giờ tới, đến 10:55'),
      findsOneWidget,
    );
    expect(tester.widget<KPill>(find.byType(KPill)).error, isTrue);
    expect(_startOff(tester), isTrue);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(host.timer.calls, isEmpty);
    expect(_fieldText, '21:00');
  });

  testWidgets('the clock passing the chosen time turns it into too far', (
    tester,
  ) async {
    final host = await _open(tester);
    _now = DateTime(2026, 3, 10, 23, 31);
    await tester.pump(sleepTimerClockRefresh);
    expect(_fieldText, '23:30');
    expect(find.text('ngày mai'), findsOneWidget);
    expect(_startOff(tester), isTrue);
    expect(host.timer.calls, isEmpty);
  });

  testWidgets('a tap just after the time passed starts nothing', (
    tester,
  ) async {
    final host = await _open(tester);
    _now = DateTime(2026, 3, 10, 23, 30, 1);
    await tapVisible(tester, _start);
    expect(host.timer.calls, isEmpty);
    expect(_fieldText, '23:30');
    expect(_startOff(tester), isTrue);
  });

  testWidgets('screen readers hear the field, ruler, buttons and error', (
    tester,
  ) async {
    await _open(tester);
    expect(
      tester.getSemantics(find.byType(EditableText)).label,
      contains('Giờ tắt'),
    );
    expect(
      tester.getSemantics(find.byType(KRuler)),
      isSemantics(label: 'Giờ tắt', value: '23:30', isSlider: true),
    );
    expect(find.bySemanticsLabel('Thêm 5 phút'), findsOneWidget);
    await _type(tester, '2100');
    expect(
      tester.getSemantics(find.byType(KPill)),
      isSemantics(
        label: 'Chỉ hẹn được trong 12 giờ tới, đến 10:55',
        isLiveRegion: true,
      ),
    );
  });

  testWidgets('arrow keys reach the row from the tiles and go on', (
    tester,
  ) async {
    await pumpSleepModal(tester, size: _desktop);
    await openSleepModal(tester);
    final row = holding(SelectionRow, 'Vào lúc…');
    var downs = 0;
    while (!focusedWithin(tester, row) && downs < 5) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
      downs++;
    }
    expect(focusedWithin(tester, row), isTrue);
    await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await tester.pump();
    expect(focusedWithin(tester, holding(SelectionRow, 'Hết bài này')), isTrue);
  });

  for (final size in const [Size(400, 800), _desktop]) {
    testWidgets('the first screen row opens the kind and takes focus back '
        'at $size', (tester) async {
      await pumpSleepModal(tester, size: size);
      await openSleepModal(tester);
      final row = holding(SelectionRow, 'Vào lúc…');
      expect(row, findsOneWidget);
      expect(find.text('Đặt giờ tắt như báo thức'), findsOneWidget);
      // Under the tiles, above the track rows.
      final y = tester.getTopLeft(row).dy;
      expect(y, greaterThan(tester.getTopLeft(find.text('15 phút')).dy));
      expect(y, lessThan(tester.getTopLeft(find.text('Theo bài')).dy));
      await tapVisible(tester, find.text('Vào lúc…'));
      expect(_field, findsOneWidget);
      final kinds = tester.widget<KSegmented<SleepTimerKind>>(
        find.byType(KSegmented<SleepTimerKind>),
      );
      expect(kinds.value, SleepTimerKind.at);
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      if (size == _desktop) expect(focusedWithin(tester, row), isTrue);
    });

    testWidgets('no overflow at 320 dp and 200 % text, $size', (tester) async {
      final narrow = size == _desktop ? _desktop : const Size(320, 700);
      await _open(tester, size: narrow, textScale: 2);
      expect(tester.takeException(), isNull);
      final field = tester.getRect(_field);
      // Between the step buttons, not under them.
      expect(
        field.left,
        greaterThanOrEqualTo(tester.getRect(_step(KIcons.remove)).right - 0.1),
      );
      expect(
        field.right,
        lessThanOrEqualTo(tester.getRect(_step(KIcons.add)).left + 0.1),
      );
      // The whole time is inside the field, not scrolled out of it.
      final scroll = tester.state<ScrollableState>(
        find.descendant(of: _field, matching: find.byType(Scrollable)),
      );
      expect(scroll.position.maxScrollExtent, 0);
      await _type(tester, '2100');
      expect(tester.takeException(), isNull);
      final text = find.textContaining('Chỉ hẹn được');
      await tester.ensureVisible(text);
      await tester.pumpAndSettle();
      expect(
        tester.renderObject<RenderParagraph>(text).didExceedMaxLines,
        isFalse,
      );
    });
  }
}
