import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'link_page_support.dart';
import 'online_ui_support.dart';
import 'results_test_support.dart';

void main() {
  Finder field() => find.byType(EditableText);

  testWidgets('a pasted link shows one "Mở link" row; Enter opens it', (
    tester,
  ) async {
    final h = await pumpOnline(tester, suggestions: ['Blinding Lights']);
    await tester.enterText(field(), pastedLink);
    await tester.pumpAndSettle();
    expect(find.text('Mở link'), findsOneWidget);
    // The row replaces the typed-text row and any suggestion.
    expect(find.text('Blinding Lights'), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(h.locationWithQuery, linkLocation);
    expect(h.history, isEmpty, reason: 'a link is never a recent search');
  });

  testWidgets('tapping the row opens the link and records nothing', (
    tester,
  ) async {
    final h = await pumpOnline(tester);
    await tester.enterText(field(), '  HTTPS://Youtu.be/x ');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mở link'));
    await tester.pumpAndSettle();
    expect(h.location, '/online/search/$sourceId/results');
    expect(h.history, isEmpty);
  });

  testWidgets('a recent search that is a link opens with no search run', (
    tester,
  ) async {
    CountingSearch.builds = 0;
    final h = await pumpOnline(
      tester,
      history: [pastedLink],
      search: CountingSearch(searchKey),
    );
    await tester.tap(find.text(pastedLink));
    await tester.pumpAndSettle();
    expect(h.location, '/online/search/$sourceId/results');
    expect(CountingSearch.builds, 0);
    expect(find.text('Từ link'), findsWidgets);
  });

  testWidgets('the row is announced as "Mở link"', (tester) async {
    final handle = tester.ensureSemantics();
    await pumpOnline(tester);
    await tester.enterText(field(), pastedLink);
    await tester.pumpAndSettle();
    expect(find.bySemanticsLabel('Mở link'), findsOneWidget);
    handle.dispose();
  });

  testWidgets('Back from the link page keeps the link in the field', (
    tester,
  ) async {
    final h = await pumpOnline(tester);
    await tester.enterText(field(), pastedLink);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mở link'));
    await tester.pumpAndSettle();
    h.router.pop();
    await tester.pumpAndSettle();
    expect(tester.widget<EditableText>(field()).controller.text, pastedLink);
    expect(find.text('Mở link'), findsOneWidget);
    expect(h.history, isEmpty);
  });

  testWidgets('plain text still searches and is recorded', (tester) async {
    final h = await pumpOnline(tester);
    await tester.enterText(field(), 'Levitating');
    await tester.pumpAndSettle();
    expect(find.text('Mở link'), findsNothing);
    await tester.testTextInput.receiveAction(TextInputAction.search);
    await tester.pumpAndSettle();
    expect(h.history, ['Levitating']);
  });
}
