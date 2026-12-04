import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/browse/source_page_state.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart';
import 'package:kanaru/src/online/ui/source/source_page_states.dart';
import 'package:kanaru/src/online/ui/source/tab_failure_view.dart';
import 'package:kanaru/src/online/ui/states/online_failure_band.dart';
import 'package:kanaru/src/online/ui/states/online_failure_view.dart';
import 'package:kanaru/src/online/ui/states/results_skeleton.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'source_shell_support.dart';

SourcePageFailed _failed(OnlineFailureKind kind) =>
    SourcePageFailed(OnlineFailure(kind));

void main() {
  testWidgets('a missing setting shows the strip and no bar', (tester) async {
    await pumpSource(tester, const SourcePageNeedsConfig(['API key']));
    expect(find.byType(OnlineFailureBand), findsOneWidget);
    expect(find.textContaining('API key'), findsOneWidget);
    expect(find.byType(KSecondaryTabBar), findsNothing);
    expect(sourcePageBlocksSearch(const SourcePageNeedsConfig(['k'])), isFalse);
  });

  testWidgets('loading shows the skeleton and no bar', (tester) async {
    await pumpSource(tester, const SourcePageLoading());
    expect(find.byType(ResultsSkeleton), findsOneWidget);
    expect(find.byType(KSecondaryTabBar), findsNothing);
  });

  testWidgets('home offline: offline view, retry, search blocked', (
    tester,
  ) async {
    final state = _failed(OnlineFailureKind.network);
    final h = await pumpSource(tester, state);
    expect(find.text('Không có mạng.'), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    expect(h.page.retries, 1);
    expect(sourcePageBlocksSearch(state), isTrue);
  });

  for (final kind in [
    OnlineFailureKind.server,
    OnlineFailureKind.timeout,
    OnlineFailureKind.gone,
    OnlineFailureKind.unsupported,
    OnlineFailureKind.pluginChanged,
  ]) {
    testWidgets('home ${kind.name}: server-down view, search blocked', (
      tester,
    ) async {
      final state = _failed(kind);
      await pumpSource(tester, state);
      expect(find.byType(OnlineFailureView), findsOneWidget);
      expect(find.text('Không kết nối được Audius.'), findsOneWidget);
      expect(sourcePageBlocksSearch(state), isTrue);
    });
  }

  testWidgets('home busy: retry view named Khám phá, search kept', (
    tester,
  ) async {
    final state = _failed(OnlineFailureKind.busy);
    final h = await pumpSource(tester, state);
    expect(find.byType(TabFailureView), findsOneWidget);
    expect(find.text('Không tải được “Khám phá”.'), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    expect(h.page.retries, 1);
    expect(sourcePageBlocksSearch(state), isFalse);
  });

  testWidgets('home internal failure: retry view calls retry', (tester) async {
    final h = await pumpSource(tester, _failed(OnlineFailureKind.internal));
    expect(find.byType(TabFailureView), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    expect(h.page.retries, 1);
  });

  testWidgets('home 429: a strip counting down, search kept', (tester) async {
    final now = DateTime(2026, 12, 4, 10);
    final state = SourcePageFailed(
      const OnlineFailure(OnlineFailureKind.rateLimited),
      now.add(const Duration(seconds: 48)),
      const Duration(minutes: 1),
    );
    await pumpSource(tester, state, clock: () => now);
    expect(find.textContaining('Tạm dừng'), findsOneWidget);
    expect(find.text('Thử lại sau 0:48'), findsOneWidget);
    expect(sourcePageBlocksSearch(state), isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('home invalid output: strip whose button opens the store', (
    tester,
  ) async {
    final state = _failed(OnlineFailureKind.invalidOutput);
    await pumpSource(tester, state);
    expect(find.byType(OnlineFailureBand), findsOneWidget);
    await tester.tap(find.text('Kiểm tra cập nhật'));
    await tester.pumpAndSettle();
    expect(find.text('plugin store'), findsOneWidget);
    expect(sourcePageBlocksSearch(state), isFalse);
  });

  testWidgets('an auth failure is a strip too', (tester) async {
    final state = _failed(OnlineFailureKind.authFailed);
    await pumpSource(tester, state);
    expect(find.byType(OnlineFailureBand), findsOneWidget);
    expect(sourcePageBlocksSearch(state), isFalse);
  });

  testWidgets('a missing plugin shows nothing', (tester) async {
    await pumpSource(tester, _failed(OnlineFailureKind.pluginMissing));
    expect(find.byType(OnlineFailureBand), findsNothing);
    expect(find.byType(OnlineFailureView), findsNothing);
    expect(
      sourcePageBlocksSearch(_failed(OnlineFailureKind.pluginMissing)),
      isFalse,
    );
  });

  testWidgets('a tab offline on first load: offline view, bar stays', (
    tester,
  ) async {
    final page = tabsPage(3);
    final state = page.withTab(
      0,
      const TabFailed(OnlineFailure(OnlineFailureKind.network)),
    );
    final h = await pumpSource(tester, state);
    expect(find.text('Không có mạng.'), findsOneWidget);
    expect(find.byType(KSecondaryTabBar), findsOneWidget);
    await tester.tap(find.text('Thử lại'));
    expect(h.page.retries, 1);
    expect(sourcePageBlocksSearch(state), isTrue);
  });

  testWidgets('another tab picked after an offline one shows its page', (
    tester,
  ) async {
    final state = tabsPage(3)
        .withTab(0, const TabFailed(OnlineFailure(OnlineFailureKind.network)));
    final h = await pumpSource(tester, state);
    await tester.tap(find.text('Tab 1'));
    await tester.pumpAndSettle();
    expect(h.page.selects, [1]);
    expect(find.text('Không có mạng.'), findsNothing);
    expect(find.text('Blinding Lights T1'), findsWidgets);
  });

  testWidgets('a state change from loading to ready swaps the body', (
    tester,
  ) async {
    final h = await pumpSource(tester, const SourcePageLoading());
    h.page.emit(tabsPage(2));
    await tester.pumpAndSettle();
    expect(find.byType(KSecondaryTabBar), findsOneWidget);
    expect(find.byType(ResultsSkeleton), findsNothing);
  });

  testWidgets('states lay out at 200 % in dark', (tester) async {
    await pumpSource(
      tester,
      _failed(OnlineFailureKind.invalidOutput),
      textScale: 2,
      brightness: Brightness.dark,
      width: 360,
    );
    expect(tester.takeException(), isNull);
  });
}
