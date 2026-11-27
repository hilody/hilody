import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/ui/online_root/online_search_root.dart';
import 'package:material_ui/material_ui.dart';

import 'failure_test_support.dart';
import 'online_ui_support.dart';

/// Every state the failure work draws, by name.
final _states = <String, OnlineSearchView Function(TestClock)>{
  'no results': (_) => const SearchEmpty(),
  'loading': (_) => const SearchLoading(),
  'offline': (_) => failed(OnlineFailureKind.network),
  'server down': (_) => failed(OnlineFailureKind.server),
  '429 with an end': (c) => failed(
    OnlineFailureKind.rateLimited,
    retryAt: c.now.add(const Duration(minutes: 3)),
  ),
  '429 without an end': (_) => failed(OnlineFailureKind.rateLimited),
  'needs config': (_) =>
      failed(OnlineFailureKind.needsConfig, fields: ['API key', 'Region']),
  'unreadable data': (_) => failed(OnlineFailureKind.invalidOutput),
  'paging failed': (_) => resultsWithPagingFailure(),
};

SearchResults resultsWithPagingFailure() =>
    resultsWithFailedPage(pagingFailed(OnlineFailureKind.server));

void main() {
  for (final width in [412.0, 1280.0]) {
    for (final dark in [false, true]) {
      for (final entry in _states.entries) {
        testWidgets(
          '${entry.key}: 200 % text, ${dark ? 'dark' : 'light'}, $width wide',
          (tester) async {
            final clock = TestClock();
            await openResults(
              tester,
              entry.value(clock),
              width: width,
              textScale: 2,
              brightness: dark ? Brightness.dark : Brightness.light,
              clock: clock,
            );
            await tester.drag(
              find.byType(CustomScrollView),
              const Offset(0, -2000),
            );
            await tester.pumpAndSettle();
            expect(tester.takeException(), isNull);
          },
        );
      }
    }
  }

  for (final width in [412.0, 1280.0]) {
    testWidgets('the root band at 200 % text, $width wide', (tester) async {
      final h = await pumpOnline(
        tester,
        location: '/online',
        width: width,
        textScale: 2,
        rootBody: (_) => const OnlineSearchRoot(installId: sourceId),
      );
      h.container
          .read(testConfigStatus.notifier)
          .set(AsyncData(configStatus(missing: ['API key', 'Region'])));
      await tester.pumpAndSettle();
      expect(find.text('Cần cấu hình: API key, Region'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
