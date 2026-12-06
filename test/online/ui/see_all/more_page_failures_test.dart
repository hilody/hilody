import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';

import '../../state/browse/browse_fixtures.dart' show failed;
import '../online_ui_support.dart'
    show testConfigStatus, TestConfigStatus, configStatus;
import 'more_page_support.dart';

void main() {
  group('first-load failures', () {
    testWidgets('busy: sentence and Thử lại, header back only', (tester) async {
      final env = await openMore(tester);
      env.client.pages.single.answer(failed(OnlineFailureKind.busy));
      await tester.pumpAndSettle();
      expect(find.text('Top Songs'), findsNothing);
      expect(find.textContaining('Top Songs'), findsOneWidget);
      await tester.tap(find.text('Thử lại'));
      await tester.pump();
      expect(env.client.pages, hasLength(2));
    });

    testWidgets('offline: centred view with Thử lại', (tester) async {
      final env = await openMore(tester);
      env.client.pages.single.answer(failed(OnlineFailureKind.network));
      await tester.pumpAndSettle();
      expect(find.text('Không có mạng.'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
    });

    testWidgets('a missing setting shows the strip and runs nothing', (
      tester,
    ) async {
      final env = await openMore(
        tester,
        overrides: [
          testConfigStatus.overrideWith(
            () => TestConfigStatus(configStatus(missing: ['API key'])),
          ),
        ],
      );
      expect(env.client.calls, isEmpty);
      expect(find.textContaining('API key'), findsWidgets);
      expect(find.text('Top Songs'), findsNothing);
    });

    testWidgets('429: the pause band, header back only', (tester) async {
      final env = await openMore(tester);
      env.client.pages.single.answer(
        failed(
          OnlineFailureKind.rateLimited,
          retryAfter: const Duration(seconds: 30),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.textContaining('429'), findsWidgets);
      expect(find.text('Top Songs'), findsNothing);
    });

    testWidgets('server down: the centred view with Thử lại', (tester) async {
      final env = await openMore(tester);
      env.client.pages.single.answer(failed(OnlineFailureKind.server));
      await tester.pumpAndSettle();
      expect(find.text('Không kết nối được Audius.'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
    });

    testWidgets('a script the install lacks: strange-data view, no Thử lại', (
      tester,
    ) async {
      final env = await openMore(
        tester,
        location: morePageLocation(script: 'gone'),
      );
      expect(env.client.calls, isEmpty);
      expect(find.text('Audius trả về dữ liệu không đọc được'), findsOneWidget);
      expect(find.text('Kiểm tra cập nhật'), findsOneWidget);
      expect(find.text('Thử lại'), findsNothing);
      expect(find.text('Top Songs'), findsNothing);
    });
  });
}
