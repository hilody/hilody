import 'package:flutter/widgets.dart' show SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/browse/tab_state.dart';
import 'package:hilody/src/online/ui/rows/online_card_row.dart';
import 'package:hilody/src/online/ui/states/results_skeleton.dart';

import 'source_page_support.dart';

void main() {
  for (final state in <TabState>[const TabIdle(), const TabLoading()]) {
    testWidgets('${state.runtimeType} shows the skeleton', (tester) async {
      await pumpTab(tester, readyPage(state));
      expect(find.byType(ResultsSkeleton), findsOneWidget);
      expect(find.bySemanticsLabel('Đang tải'), findsOneWidget);
    });
  }

  testWidgets('a failed tab shows its own message and retries', (tester) async {
    final page = await pumpTab(
      tester,
      readyPage(const TabFailed(OnlineFailure(OnlineFailureKind.server))),
    );
    expect(find.text('Không tải được “Trending”.'), findsOneWidget);
    expect(
      find.text(
        'Audius không trả lời cho tab này. Các tab khác vẫn dùng được.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Thử lại'));
    expect(page.retries, 1);
  });

  testWidgets('a tab of a busy source does not blame the source', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(const TabFailed(OnlineFailure(OnlineFailureKind.busy))),
    );
    expect(
      find.text('Nguồn đang làm việc khác, ví dụ mở bài hát. Thử lại.'),
      findsOneWidget,
    );
    expect(find.textContaining('không trả lời'), findsNothing);
  });

  testWidgets('a single page without a title is named Khám phá', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(
        const TabFailed(OnlineFailure(OnlineFailureKind.server)),
        title: null,
      ),
    );
    expect(find.text('Không tải được “Khám phá”.'), findsOneWidget);
  });

  testWidgets('a 429 puts the band at the top of the panel', (tester) async {
    final until = DateTime.now().add(const Duration(minutes: 1));
    final page = await pumpTab(
      tester,
      readyPage(
        TabFailed(
          OnlineFailure(OnlineFailureKind.rateLimited, until: until),
          until,
          const Duration(minutes: 1),
        ),
      ),
    );
    expect(find.textContaining('Tạm dừng'), findsOneWidget);
    expect(find.text('Không tải được “Trending”.'), findsNothing);
    expect(page.retries, 0);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('a failed reload keeps the rows under a band', (tester) async {
    await pumpTab(
      tester,
      readyPage(
        loadedFlat(songs(3)).copyWith(
          refreshFailure: const OnlineFailure(OnlineFailureKind.server),
        ),
      ),
    );
    expect(find.byType(OnlineCardRow), findsNWidgets(3));
    expect(find.text('Thử lại'), findsOneWidget);
    expect(find.text('Không làm mới được “Trending”.'), findsOneWidget);
  });

  testWidgets('a 429 on reload says the content is from before', (
    tester,
  ) async {
    await pumpTab(
      tester,
      readyPage(
        loadedFlat(songs(3)).copyWith(
          refreshFailure: const OnlineFailure(OnlineFailureKind.rateLimited),
        ),
      ),
    );
    expect(find.text('Đang hiện nội dung đã tải trước đó.'), findsOneWidget);
    expect(find.byType(OnlineCardRow), findsNWidgets(3));
  });

  testWidgets('animations off still lays out every state', (tester) async {
    await pumpTab(
      tester,
      readyPage(loadedFlat(songs(3), next: 'p2')),
      disableAnimations: true,
    );
    expect(tester.takeException(), isNull);
    expect(find.text('Đang tải thêm…'), findsOneWidget);
  });
}
