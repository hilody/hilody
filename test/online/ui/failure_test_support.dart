import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:material_ui/material_ui.dart';

import 'online_ui_support.dart';
import 'results_test_support.dart';

const resultsTitle = 'Kết quả cho “the weeknd”';

/// A moving clock for the countdown tests.
class TestClock {
  DateTime now = DateTime(2026, 11, 28, 12);

  DateTime call() => now;

  /// Moves the clock and the fake timers together.
  Future<void> advance(WidgetTester tester, Duration d) async {
    now = now.add(d);
    await tester.pump(d);
  }
}

Future<(OnlineHarness, FakeSearch)> openResults(
  WidgetTester tester,
  OnlineSearchView view, {
  double width = 412,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  bool disableAnimations = false,
  TestClock? clock,
  List<String> missing = const [],
}) async {
  final search = FakeSearch(view, searchKey);
  final h = await pumpOnline(
    tester,
    location: resultsLocation,
    width: width,
    textScale: textScale,
    brightness: brightness,
    disableAnimations: disableAnimations,
    clock: clock?.call,
    search: search,
    extraRoutes: pluginPageRoutes(),
    configMissing: missing,
    overrides: resultsOverrides(FakePlay()),
  );
  // A plugin that is gone has already left the page.
  if (view case SearchResults(paging: PagingFailed(:final failure))
      when failure.kind != OnlineFailureKind.pluginMissing) {
    await tester.tap(find.text('Bài hát').first);
    // Not pumpAndSettle: the countdown of a 429 never settles.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }
  return (h, search);
}

SearchFailed failed(
  OnlineFailureKind kind, {
  DateTime? retryAt,
  Duration? span,
  List<String> fields = const [],
}) => SearchFailed(OnlineFailure(kind, fieldTitles: fields), retryAt, span);

PagingFailed pagingFailed(
  OnlineFailureKind kind, {
  DateTime? retryAt,
  Duration? span,
  List<String> fields = const [],
}) => PagingFailed(OnlineFailure(kind, fieldTitles: fields), retryAt, span);

/// Rows are on the page and one page after them failed. "Tất cả" never pages,
/// so [openResults] shows such a view on its songs chip.
SearchResults resultsWithFailedPage(PagingFailed paging) =>
    // Enough rows that the strip on top and the footer are never both in view.
    resultsOf(rows: 10, next: 'p2', paging: paging);

/// The ⧉ action of a needs-config strip, by its screen-reader name.
Finder get pluginSettings => find.bySemanticsLabel('Mở cài đặt plugin');

/// [label] is a button of the strip; [enabled] is what a screen reader hears.
void expectAction(WidgetTester tester, String label, {required bool enabled}) =>
    expect(
      tester.getSemantics(find.text(label)),
      isSemantics(
        isButton: true,
        hasEnabledState: true,
        isEnabled: enabled,
        label: label,
      ),
    );

/// A widget test with semantics on, for assertions made through what a
/// screen reader hears.
void semanticsTest(
  String description,
  Future<void> Function(WidgetTester tester) body,
) => testWidgets(description, (tester) async {
  final handle = tester.ensureSemantics();
  try {
    await body(tester);
  } finally {
    handle.dispose();
  }
});
