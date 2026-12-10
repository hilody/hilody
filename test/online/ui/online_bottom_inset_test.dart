import 'package:flutter/widgets.dart' show Scrollable, ScrollableState, Size;
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/browse/tab_state.dart' show TabFailed;
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/ui/online_root/online_search_root.dart';
import 'package:kanaru/src/online/ui/states/online_failure_view.dart';

import 'online_ui_support.dart';
import 'results_page_support.dart';
import 'results_test_support.dart';
import 'source/source_page_support.dart';

/// Bottom media padding the mobile shell reports while the mini player floats
/// over the page (system inset + dock height).
const double _dock = 120;

/// Max scroll extent of the page's main scrollable.
double _extent(WidgetTester tester) => tester
    .state<ScrollableState>(find.byType(Scrollable).first)
    .position
    .maxScrollExtent;

/// Reports [_dock] of bottom padding, as the shell does, and settles.
Future<void> _dockUp(WidgetTester tester) async {
  tester.view.padding = const FakeViewPadding(bottom: _dock);
  addTearDown(tester.view.resetPadding);
  await tester.pumpAndSettle();
}

/// Scroll extent gained when the dock appears.
Future<double> _gain(WidgetTester tester) async {
  final before = _extent(tester);
  await _dockUp(tester);
  return _extent(tester) - before;
}

void main() {
  testWidgets('a flat source tab gains the dock height of scroll room', (
    tester,
  ) async {
    await pumpTab(tester, readyPage(loadedFlat(songs(30))), height: 800);
    expect(await _gain(tester), _dock);
  });

  testWidgets('the search root history gains the dock height too', (
    tester,
  ) async {
    await pumpOnline(
      tester,
      location: '/online',
      history: [for (var i = 0; i < 12; i++) 'Song number $i'],
      rootBody: (_) => const OnlineSearchRoot(installId: sourceId),
    );
    // A short window so the rows overflow it.
    tester.view.physicalSize = const Size(412, 400);
    await tester.pumpAndSettle();
    expect(await _gain(tester), _dock);
  });

  testWidgets('flat results gain the dock height of scroll room', (
    tester,
  ) async {
    await openResults(tester, resultsOf(rows: 30));
    expect(await _gain(tester), _dock);
  });

  testWidgets('an empty tab does not scroll under the dock', (tester) async {
    await pumpTab(tester, readyPage(loadedFlat(const [])));
    await _dockUp(tester);
    expect(_extent(tester), 0);
  });

  testWidgets('a failed tab does not scroll under the dock', (tester) async {
    await pumpTab(
      tester,
      readyPage(const TabFailed(OnlineFailure(OnlineFailureKind.server))),
    );
    await _dockUp(tester);
    expect(_extent(tester), 0);
  });

  testWidgets('an empty results page does not scroll under the dock', (
    tester,
  ) async {
    await openResults(tester, const SearchEmpty());
    await _dockUp(tester);
    expect(_extent(tester), 0);
  });

  testWidgets('a failed results page does not scroll under the dock', (
    tester,
  ) async {
    await openResults(
      tester,
      const SearchFailed(OnlineFailure(OnlineFailureKind.network)),
    );
    await _dockUp(tester);
    expect(_extent(tester), 0);
  });

  testWidgets('a failed results page under its heading does not scroll', (
    tester,
  ) async {
    await openResults(
      tester,
      const SearchFailed(OnlineFailure(OnlineFailureKind.server)),
    );
    expect(find.textContaining('Kết quả cho'), findsOneWidget);
    await _dockUp(tester);
    expect(_extent(tester), 0);
  });

  testWidgets('a failure taller than the room scrolls and is not clipped', (
    tester,
  ) async {
    await openResults(
      tester,
      const SearchFailed(OnlineFailure(OnlineFailureKind.server)),
      textScale: 2,
    );
    tester.view.physicalSize = const Size(412, 320);
    await _dockUp(tester);
    expect(_extent(tester), greaterThan(0));
    final scrollable = find.byType(Scrollable).first;
    await tester.drag(scrollable, const Offset(0, -2000));
    await tester.pumpAndSettle();
    final body = tester.getRect(find.byType(OnlineFailureView));
    expect(body.bottom, lessThanOrEqualTo(320 - _dock + 0.5));
  });
}
