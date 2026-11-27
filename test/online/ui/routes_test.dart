import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';

import 'online_ui_support.dart';

void main() {
  testWidgets('/online still builds its own page', (tester) async {
    await pumpOnline(tester, location: '/online');
    expect(find.text(stubText), findsOneWidget);
  });

  testWidgets('input route resolves without ?q=', (tester) async {
    await pumpOnline(tester);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      '',
    );
  });

  testWidgets('input route resolves with ?q=', (tester) async {
    await pumpOnline(
      tester,
      location: OnlineLocations.input(sourceId, q: 'Shape of You'),
    );
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      'Shape of You',
    );
  });

  testWidgets('results route resolves and shows the query', (tester) async {
    await pumpOnline(
      tester,
      location: OnlineLocations.results(sourceId, 'Blinding Lights'),
    );
    expect(find.text('Kết quả cho “Blinding Lights”'), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
  });

  for (final (name, q) in [('blank', ' '), ('2001 characters', 'a' * 2001)]) {
    testWidgets('results with a $name query leave after the frame', (
      tester,
    ) async {
      final h = await pumpOnline(tester);
      h.router.push(OnlineLocations.results(sourceId, q));
      await tester.pumpAndSettle();
      expect(h.location, '/online/search/$sourceId');
      expect(find.byType(EditableText), findsOneWidget);
    });
  }

  testWidgets('a plugin list still loading does not redirect', (tester) async {
    final h = await pumpOnline(tester, plugin: const AsyncLoading());
    expect(h.location, '/online/search/$sourceId');
    expect(find.text(stubText), findsNothing);
    expect(find.byType(EditableText), findsNothing);
  });

  testWidgets('an install that is gone goes to the root, once', (tester) async {
    final h = await pumpOnline(tester, plugin: const AsyncData(null));
    expect(h.location, '/online');
    expect(find.text(stubText), findsOneWidget);
    expect(find.byType(EditableText), findsNothing);
  });
}
