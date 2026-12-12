import 'package:flutter/services.dart' show LogicalKeyboardKey;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../support/host.dart';
import '../support/nunito.dart';

Widget _line({
  String text = 'No lyrics found',
  String? action = 'Retry',
  double width = 364,
  double scale = 1,
  VoidCallback? onTap,
  bool centered = false,
  Widget? leading,
}) => host(
  Align(
    alignment: Alignment.topLeft,
    child: SizedBox(
      width: width,
      child: KStatusLine(
        text: text,
        action: action,
        onTap: onTap,
        centered: centered,
        leading: leading,
      ),
    ),
  ),
  textScale: scale,
);

void main() {
  setUpAll(loadBundledNunito);

  testWidgets('is 32 high at 100 % and grows with the text', (tester) async {
    await tester.pumpWidget(_line(onTap: () {}));
    expect(tester.getSize(find.byType(KStatusLine)).height, 32);
    await tester.pumpWidget(_line(onTap: () {}, scale: 2));
    expect(tester.getSize(find.byType(KStatusLine)).height, greaterThan(32));
  });

  testWidgets('the whole row is one button named "text. action"', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    var taps = 0;
    await tester.pumpWidget(_line(onTap: () => taps++));
    expect(
      tester.getSemantics(find.byType(KStatusLine)),
      isSemantics(
        label: 'No lyrics found. Retry',
        isButton: true,
        isEnabled: true,
        isFocusable: true,
        hasTapAction: true,
        hasEnabledState: true,
      ),
    );
    // Tapping the text, not only the action label, acts.
    await tester.tap(find.text('No lyrics found'));
    await tester.tap(find.text('Retry'));
    expect(taps, 2);
    handle.dispose();
  });

  testWidgets('without onTap it is a line, not a button', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(_line());
    expect(find.bySemanticsLabel('No lyrics found. Retry'), findsOneWidget);
    expect(
      tester.getSemantics(find.byType(KStatusLine)),
      isNot(isSemantics(isButton: true)),
    );
    handle.dispose();
  });

  testWidgets('Enter activates a focused row', (tester) async {
    var taps = 0;
    await tester.pumpWidget(_line(onTap: () => taps++));
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    expect(taps, 1);
  });

  for (final (width, scale) in [(364.0, 1.0), (264.0, 1.0), (264.0, 2.0)]) {
    testWidgets('long text is cut, the action stays whole '
        '($width dp, $scale x)', (tester) async {
      await tester.pumpWidget(
        _line(
          text: 'A very long state sentence that cannot fit in one row',
          width: width,
          scale: scale,
          onTap: () {},
          leading: const Icon(Icons.info),
        ),
      );
      expect(tester.takeException(), isNull);
      final action = tester.getRect(find.text('Retry'));
      final row = tester.getRect(find.byType(KStatusLine));
      expect(action.right, lessThanOrEqualTo(row.right));
      expect(action.left, greaterThanOrEqualTo(row.left));
      final text = tester.widget<Text>(
        find.textContaining('A very long state'),
      );
      expect(text.overflow, TextOverflow.ellipsis);
      expect(text.maxLines, 1);
    });
  }

  testWidgets('centered content sits in the middle of a wide row', (
    tester,
  ) async {
    await tester.pumpWidget(_line(centered: true, onTap: () {}));
    final row = tester.getRect(find.byType(KStatusLine));
    final text = tester.getRect(find.text('No lyrics found'));
    final action = tester.getRect(find.text('Retry'));
    final content = text.expandToInclude(action);
    expect(content.center.dx, closeTo(row.center.dx, 12));
  });

  testWidgets('no action: only the text', (tester) async {
    await tester.pumpWidget(_line(action: null, onTap: () {}));
    expect(find.text('Retry'), findsNothing);
    expect(find.text('No lyrics found'), findsOneWidget);
  });

  testWidgets('a leading icon takes the size and colour of the row', (
    tester,
  ) async {
    await tester.pumpWidget(_line(leading: const Icon(Icons.info)));
    final icon = find.byIcon(Icons.info);
    final theme = IconTheme.of(tester.element(icon));
    expect(theme.size, 18);
    expect(
      theme.color,
      Theme.of(tester.element(icon)).colorScheme.onSurfaceVariant,
    );
  });

  testWidgets('an action wider than the row shrinks to fit, uncut', (
    tester,
  ) async {
    await tester.pumpWidget(
      _line(
        width: 240,
        scale: 2,
        action: 'Search for it online',
        leading: const Icon(Icons.info),
      ),
    );
    expect(tester.takeException(), isNull);
    final row = tester.getRect(find.byType(KStatusLine));
    expect(
      tester.getRect(find.text('Search for it online')).right,
      lessThanOrEqualTo(row.right),
    );
  });
}
