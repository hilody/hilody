import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/state/home/home_see_all_list.dart';
import 'package:hilody/src/screens/home/ui/see_all/home_see_all_body.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

const _rowHeight = 60.0;

/// A body over plain `int` rows of fixed height.
Future<({List<String> events})> _pump(
  WidgetTester tester,
  HomeSeeAllState<int, int> state, {
  double height = 600,
  List<String>? events,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(400, height);
  addTearDown(tester.view.reset);
  final log = events ?? <String>[];
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        theme: buildHilodyTheme(brightness: Brightness.light),
        locale: const Locale('en'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: HomeSeeAllBody<int, int>(
            state: state,
            onRetry: () => log.add('retry'),
            onLoadNext: () => log.add('next'),
            emptyIcon: KIcons.songs,
            emptyText: 'Nothing here',
            rows: (context, rows) => [
              SliverFixedExtentList(
                itemExtent: _rowHeight,
                delegate: SliverChildBuilderDelegate(
                  (context, i) => SizedBox(
                    height: _rowHeight,
                    child: Text('row ${rows[i]}'),
                  ),
                  childCount: rows.length,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
  await tester.pump();
  return (events: log);
}

HomeSeeAllState<int, int> _state({
  required int keys,
  required int loaded,
  bool loading = false,
  bool failed = false,
  bool ready = true,
}) => HomeSeeAllState(
  keys: [for (var i = 0; i < keys; i++) i],
  rows: [for (var i = 0; i < loaded; i++) i],
  loaded: loaded,
  loading: loading,
  failed: failed,
  ready: ready,
);

void main() {
  testWidgets('nothing while the first read runs', (tester) async {
    await _pump(tester, const HomeSeeAllState());
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.text('Nothing here'), findsNothing);
    expect(find.text('Could not load the list'), findsNothing);
  });

  testWidgets('the empty sentence once an empty list was read', (tester) async {
    await _pump(tester, _state(keys: 0, loaded: 0, loading: false));
    expect(find.text('Nothing here'), findsOneWidget);
  });

  testWidgets('a failed first read: the message and a retry', (tester) async {
    final p = await _pump(
      tester,
      const HomeSeeAllState(loading: false, failed: true),
    );
    expect(find.text('Could not load the list'), findsOneWidget);
    await tester.tap(find.widgetWithText(KErrorAction, 'Try again'));
    expect(p.events, ['retry']);
  });

  testWidgets('a failed next page keeps the rows and shows a retry notice', (
    tester,
  ) async {
    final p = await _pump(tester, _state(keys: 100, loaded: 50, failed: true));
    expect(find.text('row 0'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byType(KInlineNotice),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.byType(KInlineNotice), findsOneWidget);
    final retry = find.descendant(
      of: find.byType(KInlineNotice),
      matching: find.text('Try again'),
    );
    await tester.ensureVisible(retry);
    await tester.pump();
    await tester.tap(retry);
    expect(p.events, contains('retry'));
    // A failed list does not ask for more by itself.
    expect(p.events, isNot(contains('next')));
  });

  group('the next page', () {
    testWidgets('a short first page on a tall window asks for the second', (
      tester,
    ) async {
      // 3 rows of 60 in a 600 high window: nothing to scroll, more keys wait.
      final p = await _pump(tester, _state(keys: 100, loaded: 3));
      expect(p.events, ['next']);
    });

    testWidgets('a full page asks only when scrolled within a viewport', (
      tester,
    ) async {
      // 50 rows = 3000 high; the viewport is 600.
      final p = await _pump(tester, _state(keys: 100, loaded: 50));
      expect(p.events, isEmpty);
      final list = find.byType(Scrollable).first;
      await tester.drag(list, const Offset(0, -1500));
      await tester.pump();
      expect(p.events, isEmpty, reason: 'still more than a viewport away');
      await tester.drag(list, const Offset(0, -1200));
      await tester.pump();
      expect(p.events, contains('next'));
    });

    testWidgets('a page that landed with its rows gone asks again', (
      tester,
    ) async {
      // Page 2 was read but every row had vanished: `loaded` did not move,
      // nothing scrolls, so no notification would come by itself.
      final p = await _pump(
        tester,
        _state(keys: 100, loaded: 3, loading: true),
      );
      expect(p.events, isEmpty);
      await _pump(tester, _state(keys: 100, loaded: 3), events: p.events);
      expect(p.events, ['next']);
    });

    testWidgets('not while a page is loading', (tester) async {
      final p = await _pump(
        tester,
        _state(keys: 100, loaded: 3, loading: true),
      );
      expect(p.events, isEmpty);
    });

    testWidgets('not at the end of the list', (tester) async {
      final p = await _pump(tester, _state(keys: 37, loaded: 37));
      expect(p.events, isEmpty);
    });
  });
}
