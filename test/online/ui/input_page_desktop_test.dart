import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart';

import 'online_ui_support.dart';

const _recent = ['Blinding Lights', 'Shape of You', 'Levitating'];

void main() {
  Finder field() => find.byType(EditableText);

  testWidgets('desktop: focus ring leaves the bar when focus moves', (
    tester,
  ) async {
    await pumpOnline(tester, width: 1280, history: _recent);
    BoxDecoration bar() => tester
        .widgetList<DecoratedBox>(find.byType(DecoratedBox))
        .map((b) => b.decoration)
        .whereType<BoxDecoration>()
        .firstWhere((d) => d.borderRadius == KRadius.xl);
    expect(bar().border, isNotNull);
    await key(tester, LogicalKeyboardKey.tab);
    expect(tester.widget<EditableText>(field()).focusNode.hasFocus, isFalse);
    expect(bar().border, isNull);
  });

  testWidgets('200 % text at desktop width: bar grows with the text', (
    tester,
  ) async {
    await pumpOnline(tester, width: 1280, textScale: 2);
    await tester.enterText(field(), 'Blinding Lights');
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final h = tester.getSize(find.byType(EditableText)).height;
    final bar = tester.getSize(
      find
          .ancestor(
            of: find.byType(EditableText),
            matching: find.byType(ConstrainedBox),
          )
          .first,
    );
    expect(bar.height, greaterThanOrEqualTo(h));
    expect(h, greaterThanOrEqualTo(2 * 16));
  });

  testWidgets('blank Enter and a 2001-rune suggestion open nothing', (
    tester,
  ) async {
    final long = 'a' * 2001;
    final h = await pumpOnline(tester, history: _recent, suggestions: [long]);
    await tester.enterText(field(), '   ');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(h.location, '/online/search/$sourceId');
    expect(h.history, _recent);

    await tester.enterText(field(), 'aaa');
    await tester.pumpAndSettle();
    await tester.tap(find.text(long));
    await tester.pumpAndSettle();
    expect(h.location, '/online/search/$sourceId');
    expect(h.history, _recent);
  });

  testWidgets('a valid query is recorded and opens results', (tester) async {
    final h = await pumpOnline(tester);
    await tester.enterText(field(), 'Blinding Lights');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(h.location, '/online/search/$sourceId/results');
    expect(h.history, ['Blinding Lights']);
  });

  testWidgets('desktop keys: Tab to a row, ↓ next, Delete removes', (
    tester,
  ) async {
    final h = await pumpOnline(tester, width: 1280, history: _recent);
    // The first Tab stop is now "Xoá tất cả" on the heading row.
    await key(tester, LogicalKeyboardKey.tab);
    await key(tester, LogicalKeyboardKey.tab);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.delete);
    expect(h.history, ['Blinding Lights', 'Levitating']);
    expect(find.text('Đã xoá “Shape of You” khỏi lịch sử tìm'), findsOneWidget);
  });

  testWidgets('desktop keys: ↑ goes back up, Enter opens the row', (
    tester,
  ) async {
    final h = await pumpOnline(tester, width: 1280, history: _recent);
    // The first Tab stop is now "Xoá tất cả" on the heading row.
    await key(tester, LogicalKeyboardKey.tab);
    await key(tester, LogicalKeyboardKey.tab);
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.arrowUp);
    await key(tester, LogicalKeyboardKey.enter);
    expect(h.location, '/online/search/$sourceId/results');
    expect(h.history.first, 'Blinding Lights');
  });

  testWidgets('desktop: ↓ in the field goes to the first history row', (
    tester,
  ) async {
    final h = await pumpOnline(tester, width: 1280, history: _recent);
    expect(tester.widget<EditableText>(field()).focusNode.hasFocus, isTrue);

    await key(tester, LogicalKeyboardKey.arrowDown);
    expect(tester.widget<EditableText>(field()).focusNode.hasFocus, isFalse);
    await key(tester, LogicalKeyboardKey.enter);
    // The first row is "Blinding Lights" (a recent search): Enter runs it.
    expect(h.location, '/online/search/$sourceId/results');
    expect(h.history.first, 'Blinding Lights');
  });

  testWidgets('desktop: ↓ in the field goes to the first suggestion', (
    tester,
  ) async {
    final h = await pumpOnline(
      tester,
      width: 1280,
      suggestions: ['Blinding Lights', 'Blinding'],
    );
    await tester.enterText(field(), 'Blin');
    await tester.pumpAndSettle();
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.enter);
    expect(h.location, '/online/search/$sourceId/results');
    expect(h.history.first, 'Blinding Lights');
  });

  for (final (name, dark) in [('light', false), ('dark', true)]) {
    testWidgets('200 % text, $name: no overflow', (tester) async {
      await pumpOnline(
        tester,
        textScale: 2,
        brightness: dark ? Brightness.dark : Brightness.light,
        history: [..._recent, 'A very long recent search ' * 5],
      );
      expect(tester.takeException(), isNull);
      await tester.enterText(field(), 'Blinding');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('desktop: ↓ goes to the first row after an undo', (tester) async {
    final h = await pumpOnline(tester, width: 1280, history: _recent);
    await tester.tap(find.byIcon(KIcons.close).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hoàn tác'));
    await tester.pumpAndSettle();
    expect(h.history, _recent);
    await tester.tap(field());
    await tester.pump();
    await key(tester, LogicalKeyboardKey.arrowDown);
    await key(tester, LogicalKeyboardKey.enter);
    expect(h.history.first, 'Blinding Lights');
    expect(h.location, '/online/search/$sourceId/results');
  });
}
