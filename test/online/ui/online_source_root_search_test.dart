import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/ui/source/source_page.dart';
import 'package:kanaru_ui/kanaru_ui.dart';

import '../state/browse/browse_test_support.dart';

import 'online_source_root_support.dart';

void main() {
  testWidgets('the offline view hides the search button', (tester) async {
    final env = await pumpRoot(tester);
    env.client.homes.single.answer(failed(OnlineFailureKind.network));
    await tester.pumpAndSettle();
    expect(find.text('Không có mạng.'), findsOneWidget);
    expect(searchButton, findsNothing);
    expect(
      find.byWidgetPredicate(
        (w) => w is KIconButton && w.tooltip == 'Tiện ích: Audius',
      ),
      findsOneWidget,
    );
  });

  testWidgets('the server-down view hides it too', (tester) async {
    final env = await pumpRoot(tester);
    env.client.homes.single.answer(failed(OnlineFailureKind.server));
    await tester.pumpAndSettle();
    expect(searchButton, findsNothing);
  });

  testWidgets('a busy source keeps the search button', (tester) async {
    final env = await pumpRoot(tester);
    env.client.homes.single.answer(failed(OnlineFailureKind.busy));
    await tester.pumpAndSettle();
    expect(searchButton, findsOneWidget);
  });

  testWidgets('the button comes back after a retry succeeds', (tester) async {
    final env = await pumpRoot(tester);
    env.client.homes.single.answer(failed(OnlineFailureKind.network));
    await tester.pumpAndSettle();
    expect(searchButton, findsNothing);
    await tester.tap(find.text('Thử lại'));
    await tester.pump();
    env.client.homes.last.answer(homeTabs(['Hot', 'New']));
    await tester.pumpAndSettle();
    expect(searchButton, findsOneWidget);
  });

  testWidgets('a missing setting runs nothing and keeps the button', (
    tester,
  ) async {
    final env = await pumpRoot(tester, configMissing: ['API key']);
    expect(find.byType(SourcePage), findsOneWidget);
    expect(env.client.calls, isEmpty);
    expect(searchButton, findsOneWidget);
  });
}
