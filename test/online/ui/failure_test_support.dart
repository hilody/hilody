import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/domain/failure/online_failure.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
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

/// Rows are on the page and one page after them failed.
SearchResults resultsWithFailedPage(PagingFailed paging) =>
    resultsOf(next: 'p2', paging: paging);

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
