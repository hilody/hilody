import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/src/widgets/setup/k_hex_color_field.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';

const _message = 'Mã chưa đủ 6 ký tự: màu chưa đổi.';

void main() {
  test('parse rule table', () {
    const cases = <String, int?>{
      '#E53935': 0xFFE53935,
      'E53935': 0xFFE53935,
      '#e53935': 0xFFE53935,
      '  #E53935  ': 0xFFE53935,
      '#000000': 0xFF000000,
      '#E5393': null,
      '#E53935FF': 0xFFE53935,
      '#E539355': null,
      '': null,
      '#': null,
      '##E53935': null,
      'GGGGGG': null,
      '#E5 3935': null,
    };
    cases.forEach((text, want) {
      expect(parseHexColorCode(text)?.toARGB32(), want, reason: '"$text"');
    });
  });

  Widget field(
    Color value, {
    List<Color>? changed,
    List<String>? submitted,
    Color dot = const Color(0xFF123456),
  }) => Padding(
    padding: const EdgeInsets.all(24),
    child: KHexColorField(
      value: value,
      dot: dot,
      label: 'Mã màu',
      incompleteMessage: _message,
      onChanged: (c) => changed?.add(c),
      onSubmitted: () => submitted?.add('x'),
    ),
  );

  TextField input(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField));

  testWidgets('the code row is vertically centred in the 48 high box', (
    tester,
  ) async {
    useWindow(tester, const Size(360, 640));
    await tester.pumpWidget(host(field(const Color(0xFF7B2CBF))));
    final box = find.byWidgetPredicate(
      (w) => w is DecoratedBox && w.decoration is ShapeDecoration,
    );
    final boxRect = tester.getRect(box);
    expect(boxRect.height, 48);
    final inputCentre = tester.getCenter(find.byType(TextField)).dy;
    expect(inputCentre, closeTo(boxRect.center.dy, 0.5));
  });

  testWidgets('the whole code fits at 200 % text on a 360 wide phone', (
    tester,
  ) async {
    useWindow(tester, const Size(360, 640));
    await tester.pumpWidget(host(field(const Color(0xFF7B2CBF)), textScale: 2));
    final width = tester.getSize(find.byType(TextField)).width;
    final style = input(tester).style!;
    final painter = TextPainter(
      text: TextSpan(text: '7B2CBF', style: style),
      textDirection: TextDirection.ltr,
      textScaler: const TextScaler.linear(2),
    )..layout();
    expect(painter.width, lessThanOrEqualTo(width));
    painter.dispose();
    expect(tester.takeException(), isNull);
  });

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump();
  }

  Color? borderColour(WidgetTester tester) {
    final box = tester.widget<DecoratedBox>(
      find
          .descendant(
            of: find.byType(KHexColorField),
            matching: find.byType(DecoratedBox),
          )
          .first,
    );
    final shape = (box.decoration as ShapeDecoration).shape;
    return (shape as RoundedRectangleBorder).side.color;
  }

  testWidgets('shows the code without #, Telex-safe input settings', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(host(field(const Color(0xFF00ACC1))));
    expect(input(tester).controller!.text, '00ACC1');
    expect(find.text('#'), findsOneWidget);
    final f = input(tester);
    expect(f.autocorrect, isFalse);
    expect(f.enableSuggestions, isFalse);
    expect(f.keyboardType, TextInputType.visiblePassword);
  });

  testWidgets('typing is filtered to hex digits, upper case, 6 at most', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(host(field(const Color(0xFF00ACC1))));
    await type(tester, '#zz12abXY3456789');
    expect(input(tester).controller!.text, '12AB34');
  });

  testWidgets('a full code is reported at once, with or without #', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 400));
    final changed = <Color>[];
    await tester.pumpWidget(
      host(field(const Color(0xFF00ACC1), changed: changed)),
    );
    await type(tester, 'e53935');
    expect(changed, [const Color(0xFFE53935)]);
    await type(tester, '#12AB34');
    expect(changed.last, const Color(0xFF12AB34));
  });

  testWidgets('pasting RRGGBBAA drops the alpha', (tester) async {
    useWindow(tester, const Size(400, 400));
    final changed = <Color>[];
    await tester.pumpWidget(
      host(field(const Color(0xFF00ACC1), changed: changed)),
    );
    await type(tester, '#ff0000ff');
    expect(changed, [const Color(0xFFFF0000)]);
    expect(input(tester).controller!.text, 'FF0000');
  });

  testWidgets(
    'a partial code changes nothing outside: error border and message',
    (tester) async {
      useWindow(tester, const Size(400, 400));
      final changed = <Color>[];
      final submitted = <String>[];
      await tester.pumpWidget(
        host(
          field(
            const Color(0xFF00ACC1),
            changed: changed,
            submitted: submitted,
          ),
        ),
      );
      final scheme = Theme.of(tester.element(find.byType(KHexColorField)))
          .colorScheme;
      expect(find.text(_message), findsNothing);

      await type(tester, '12');
      expect(changed, isEmpty);
      expect(find.text(_message), findsOneWidget);
      expect(borderColour(tester), scheme.error);

      // Enter on a partial code does nothing.
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(submitted, isEmpty);

      // Completing it clears the error.
      await type(tester, '12AB34');
      expect(find.text(_message), findsNothing);
      expect(changed, [const Color(0xFF12AB34)]);
    },
  );

  testWidgets('Enter on a full code submits', (tester) async {
    useWindow(tester, const Size(400, 400));
    final submitted = <String>[];
    await tester.pumpWidget(
      host(field(const Color(0xFF00ACC1), submitted: submitted)),
    );
    await type(tester, 'E53935');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(submitted, hasLength(1));
  });

  testWidgets(
    'a new value from outside rewrites the text and clears the error',
    (tester) async {
      useWindow(tester, const Size(400, 400));
      await tester.pumpWidget(host(field(const Color(0xFF00ACC1))));
      await type(tester, '12');
      expect(find.text(_message), findsOneWidget);
      await tester.pumpWidget(host(field(const Color(0xFFE53935))));
      expect(input(tester).controller!.text, 'E53935');
      expect(find.text(_message), findsNothing);
    },
  );

  testWidgets('the value echoed back after typing does not rewrite the text', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(host(field(const Color(0xFF00ACC1))));
    await type(tester, 'e53935');
    // The parent now holds what was typed.
    await tester.pumpWidget(host(field(const Color(0xFFE53935))));
    expect(input(tester).controller!.text, 'E53935');
  });

  testWidgets('the dot shows the colour the caller gives', (tester) async {
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(
      host(field(const Color(0xFF00ACC1), dot: const Color(0xFFABCDEF))),
    );
    final dots = tester.widgetList<DecoratedBox>(
      find.descendant(
        of: find.byType(KHexColorField),
        matching: find.byType(DecoratedBox),
      ),
    );
    expect(
      dots.any(
        (d) =>
            d.decoration is BoxDecoration &&
            (d.decoration as BoxDecoration).color == const Color(0xFFABCDEF),
      ),
      isTrue,
    );
  });

  testWidgets('semantics: a text field named by the label', (tester) async {
    useWindow(tester, const Size(400, 400));
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(field(const Color(0xFF00ACC1))));
    expect(find.bySemanticsLabel('Mã màu'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('200 % text does not overflow', (tester) async {
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(host(field(const Color(0xFF00ACC1)), textScale: 2));
    await type(tester, '12');
    expect(tester.takeException(), isNull);
  });

  Future<void> edit(WidgetTester tester, String text, int caret) async {
    tester.testTextInput.updateEditingValue(
      TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: caret),
      ),
    );
    await tester.pump();
  }

  testWidgets('editing in the middle keeps the caret', (tester) async {
    useWindow(tester, const Size(400, 400));
    await tester.pumpWidget(host(field(const Color(0xFF1E88E5))));
    await tester.showKeyboard(find.byType(TextField));
    await edit(tester, '188E5', 1);
    expect(input(tester).controller!.selection.baseOffset, 1);
    expect(input(tester).controller!.text, '188E5');
  });

  testWidgets('inserting a digit into a full code is refused', (tester) async {
    useWindow(tester, const Size(400, 400));
    final changed = <Color>[];
    await tester.pumpWidget(
      host(field(const Color(0xFF1E88E5), changed: changed)),
    );
    await tester.showKeyboard(find.byType(TextField));
    await edit(tester, '1E8F8E5', 4);
    expect(input(tester).controller!.text, '1E88E5');
    expect(changed, isEmpty);
  });

  testWidgets('pasting into a full code replaces it, alpha dropped', (
    tester,
  ) async {
    useWindow(tester, const Size(400, 400));
    final changed = <Color>[];
    await tester.pumpWidget(
      host(field(const Color(0xFF1E88E5), changed: changed)),
    );
    await tester.showKeyboard(find.byType(TextField));
    await edit(tester, '1E88E5#FF0000FF', 15);
    expect(input(tester).controller!.text, 'FF0000');
    expect(changed, [const Color(0xFFFF0000)]);
  });

  testWidgets('the focused code field draws no ring of its own', (
    tester,
  ) async {
    useWindow(tester, const Size(360, 640));
    await tester.pumpWidget(host(field(const Color(0xFF7B2CBF))));
    await tester.tap(find.byType(TextField));
    await tester.pumpAndSettle();
    final primary = Theme.of(tester.element(find.byType(TextField)))
        .colorScheme
        .primary;
    expect(
      find.byType(InputDecorator),
      isNot(
        paints
          ..rrect(color: primary, strokeWidth: 2, style: PaintingStyle.stroke),
      ),
    );
  });
}
