import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';
import 'package:kanaru/src/online/ui/states/online_icons.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import 'online_ui_support.dart';

const _recent = ['Blinding Lights', 'Shape of You', 'Levitating'];

void main() {
  Finder field() => find.byType(EditableText);
  Finder fillButtons() => iconButton(onlineFillQueryIcon);

  testWidgets('autofocus on the field', (tester) async {
    await pumpOnline(tester);
    expect(tester.widget<EditableText>(field()).focusNode.hasFocus, isTrue);
  });

  testWidgets('nothing typed shows the recent searches', (tester) async {
    await pumpOnline(tester, history: _recent);
    expect(find.text('Tìm gần đây'), findsOneWidget);
    for (final q in _recent) {
      expect(find.text(q), findsOneWidget);
    }
  });

  testWidgets('typing shows the suggestions, each with ↖', (tester) async {
    final h = await pumpOnline(
      tester,
      history: _recent,
      suggestions: ['Blinding Lights', 'Blinding Lights (Remix)'],
    );
    await tester.enterText(field(), 'bli');
    await tester.pumpAndSettle();
    expect(h.suggest.typedLog, ['bli']);
    expect(find.text('Tìm gần đây'), findsNothing);
    expect(find.text('Blinding Lights (Remix)'), findsOneWidget);
    expect(fillButtons(), findsNWidgets(2));
  });

  testWidgets('no suggestion: one row with the typed text, no ↖', (
    tester,
  ) async {
    await pumpOnline(tester);
    await tester.enterText(field(), 'Levitating');
    await tester.pumpAndSettle();
    expect(find.text('Levitating'), findsNWidgets(2)); // field + row
    expect(fillButtons(), findsNothing);
  });

  testWidgets('↖ fills the field, focuses it and tells Enter', (tester) async {
    await pumpOnline(tester, suggestions: ['Blinding Lights']);
    await tester.enterText(field(), 'bl');
    await tester.pumpAndSettle();
    await tester.tap(fillButtons());
    await tester.pumpAndSettle();
    final e = tester.widget<EditableText>(field());
    expect(e.controller.text, 'Blinding Lights');
    expect(e.controller.selection.isCollapsed, isTrue);
    expect(e.focusNode.hasFocus, isTrue);
    expect(find.text('Enter để tìm'), findsOneWidget);
  });

  testWidgets('tapping a suggestion or a recent search opens results', (
    tester,
  ) async {
    final h = await pumpOnline(tester, history: _recent);
    await tester.tap(find.text('Shape of You'));
    await tester.pumpAndSettle();
    expect(h.location, '/online/search/$sourceId/results');
    expect(h.history.first, 'Shape of You');
    expect(h.suggest.submits, 1);
  });

  testWidgets('Back from results keeps the text and asks suggestions again', (
    tester,
  ) async {
    final h = await pumpOnline(tester, suggestions: ['Blinding Lights']);
    await tester.enterText(field(), 'Blinding');
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    h.suggest.typedLog.clear();
    await tester.tap(iconButton(KIcons.back));
    await tester.pumpAndSettle();
    expect(h.location, '/online/search/$sourceId');
    expect(tester.widget<EditableText>(field()).controller.text, 'Blinding');
    expect(h.suggest.typedLog, ['Blinding']);
    expect(find.text('Blinding Lights'), findsOneWidget);
  });

  testWidgets('a text from the link is asked for suggestions after the frame', (
    tester,
  ) async {
    final h = await pumpOnline(
      tester,
      location: OnlineLocations.input(sourceId, q: 'Levitating'),
    );
    expect(h.suggest.typedLog, ['Levitating']);
  });

  testWidgets('typed before the plugin row loads: suggestions come after', (
    tester,
  ) async {
    final h = await pumpOnline(tester, suggestions: ['Blinding Lights']);
    h.container.read(testCapabilities.notifier).set(null);
    await tester.pump();
    await tester.enterText(field(), 'bli');
    await tester.pumpAndSettle();
    h.suggest.typedLog.clear();
    h.container
        .read(testCapabilities.notifier)
        .set(const OnlineCapabilities(autocomplete: true));
    await tester.pumpAndSettle();
    expect(h.suggest.typedLog, ['bli']);
    expect(find.text('Blinding Lights'), findsOneWidget);
  });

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
}
