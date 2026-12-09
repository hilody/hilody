import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/library/state/history/local_day_provider.dart';
import 'package:kanaru/src/library/state/home/home_store_provider.dart';
import 'package:kanaru/src/library/ui/most_played/range_dialog/history_calendar_style.dart';
import 'package:kanaru/src/library/ui/most_played/range_dialog/history_range_dialog.dart';
import 'package:kanaru/src/screens/home/ui/added_window_chips.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../support/icon_button_finders.dart';
import '../../../home/state/fake_home_store.dart';

Finder _day(int month, int day) =>
    find.byKey(historyDayCellKey(DateTime(2026, month, day)));

HistoryDayCell _cell(WidgetTester tester, int month, int day) =>
    tester.widget<HistoryDayCell>(
      find.ancestor(
        of: _day(month, day),
        matching: find.byType(HistoryDayCell),
      ),
    );

/// Opens the dialog over the days songs were added: [store] holds them.
Future<List<HistoryDayRange?>> _open(
  WidgetTester tester,
  FakeHomeStore store, {
  Locale locale = const Locale('vi'),
}) async {
  final results = <HistoryDayRange?>[];
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        homeStoreProvider.overrideWithValue(store),
        historyClockProvider.overrideWithValue(() => DateTime(2026, 12, 9, 12)),
      ],
      child: MaterialApp(
        theme: buildKanaruTheme(brightness: Brightness.light),
        locale: locale,
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async => results.add(
                await showHistoryRangeDialog(
                  context,
                  source: homeAddedRangeSource,
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return results;
}

void main() {
  late FakeHomeStore store;

  setUp(() {
    store = FakeHomeStore()
      ..bounds = (
        first: DateTime(2026, 11, 20, 9).millisecondsSinceEpoch,
        last: DateTime(2026, 12, 5, 9).millisecondsSinceEpoch,
      )
      ..addedOn = [
        DateTime(2026, 11, 25, 10),
        DateTime(2026, 12, 2, 10),
        DateTime(2026, 12, 2, 18),
      ];
  });
  tearDown(() => store.close());

  testWidgets('the days to pick run from the first addition to today', (
    tester,
  ) async {
    await _open(tester, store);
    // The newest addition (5 Dec) is before today: today ends the range.
    expect(_cell(tester, 12, 9).isDisabled, isFalse);
    expect(_cell(tester, 12, 10).isDisabled, isTrue);
    await tester.tap(byIconButton('Tháng trước'));
    await tester.pumpAndSettle();
    expect(_cell(tester, 11, 20).isDisabled, isFalse);
    expect(_cell(tester, 11, 19).isDisabled, isTrue);
    // The first addition is in November: October is not reachable.
    expect(
      tester.widget<KIconButton>(byIconButton('Tháng trước')).onPressed,
      isNull,
    );
  });

  testWidgets('a dot sits on each day with an addition, once per day', (
    tester,
  ) async {
    await _open(tester, store);
    expect(_cell(tester, 12, 2).hasPlays, isTrue);
    expect(_cell(tester, 12, 3).hasPlays, isFalse);
    await tester.tap(byIconButton('Tháng trước'));
    await tester.pumpAndSettle();
    expect(_cell(tester, 11, 25).hasPlays, isTrue);
    expect(_cell(tester, 11, 24).hasPlays, isFalse);
    // Every read asked for the 42 days of one grid, nothing else.
    final reads = store.calls.where((c) => c.startsWith('days')).toList();
    expect(reads, isNotEmpty);
    for (final r in reads) {
      final p = r.split(' ');
      final days = DateTime.fromMillisecondsSinceEpoch(int.parse(p[2]))
          .difference(DateTime.fromMillisecondsSinceEpoch(int.parse(p[1])))
          .inHours;
      expect(days, inInclusiveRange(42 * 24 - 1, 42 * 24 + 1), reason: r);
    }
    expect(store.calls.where((c) => c.startsWith('infos')), isEmpty);
    expect(store.calls.where((c) => c.startsWith('added ')), isEmpty);
  });

  testWidgets('a screen reader hears that songs were added on a dotted day', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _open(tester, store);
    String label(int d) => tester.getSemantics(_day(12, d)).label;
    expect(label(2), contains('Có bài mới thêm'));
    expect(label(3), isNot(contains('Có bài mới thêm')));
    expect(label(2), isNot(contains('Có lượt nghe')));
    handle.dispose();
  });

  testWidgets('no song in the library: nothing to pick, no dialog', (
    tester,
  ) async {
    store.bounds = null;
    final results = await _open(tester, store);
    expect(find.byType(HistoryRangePicker), findsNothing);
    expect(results, [null]);
  });

  testWidgets('a range is picked and saved like in Phát nhiều nhất', (
    tester,
  ) async {
    final results = await _open(tester, store);
    await tester.tap(_day(12, 1));
    await tester.pumpAndSettle();
    await tester.tap(_day(12, 3));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
    expect(results.single, (
      start: DateTime(2026, 12, 1),
      end: DateTime(2026, 12, 3),
    ));
  });
}
