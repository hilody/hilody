import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/ui/online_root/online_search_root.dart';

import 'online_ui_support.dart';

import 'package:kanaru/src/online/ui/states/online_icons.dart';

const _root = OnlineSearchRoot(installId: sourceId);

void main() {
  testWidgets('a history row opens its results', (tester) async {
    final h = await pumpOnline(
      tester,
      location: '/online',
      history: ['Blinding Lights'],
      rootBody: (_) => _root,
    );
    await tester.tap(find.text('Blinding Lights'));
    await tester.pumpAndSettle();
    expect(h.location, '/online/search/$sourceId/results');
  });

  testWidgets('Back from a history row\'s results lands on the input page', (
    tester,
  ) async {
    final h = await pumpOnline(
      tester,
      location: '/online',
      history: ['Blinding Lights'],
      rootBody: (_) => _root,
    );
    await tester.tap(find.text('Blinding Lights'));
    await tester.pumpAndSettle();
    expect(h.location, '/online/search/$sourceId/results');
    h.router.pop();
    await tester.pumpAndSettle();
    expect(h.location, '/online/search/$sourceId');
    expect(h.suggest.typedLog, contains('Blinding Lights'));
    h.router.pop();
    await tester.pumpAndSettle();
    expect(h.location, '/online');
  });

  testWidgets('↖ opens the input page with the query in the box', (
    tester,
  ) async {
    final h = await pumpOnline(
      tester,
      location: '/online',
      history: ['Levitating'],
      rootBody: (_) => _root,
    );
    await tester.tap(iconButton(onlineFillQueryIcon));
    await tester.pumpAndSettle();
    expect(h.location, '/online/search/$sourceId');
    expect(h.suggest.typedLog, ['Levitating']);
  });

  testWidgets('empty history names the source', (tester) async {
    await pumpOnline(tester, location: '/online', rootBody: (_) => _root);
    expect(find.text('Tìm trên Audius.'), findsOneWidget);
  });
}
