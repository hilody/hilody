import 'dart:ui' show Tristate;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/library/domain/home/home_windows.dart';
import 'package:kanaru/src/library/state/history/local_day_provider.dart';
import 'package:kanaru/src/library/state/home/home_shelf_providers.dart';
import 'package:kanaru/src/library/state/home/home_store_provider.dart';
import 'package:kanaru/src/library/ui/most_played/range_dialog/history_calendar_style.dart';
import 'package:kanaru/src/library/ui/most_played/range_dialog/history_range_dialog.dart';
import 'package:kanaru/src/screens/home/ui/added_window_chips.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../library/home/state/fake_home_store.dart';

/// What a page does with the chips: keeps the pick in the session choice.
class _Page extends ConsumerWidget {
  const _Page();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final picked = ref.watch(addedWindowChoiceProvider).picked;
    return AddedWindowChips(
      selected: picked ?? const HomeAddedPreset(HomeAddedWindow.day7),
      onPicked: ref.read(addedWindowChoiceProvider.notifier).choose,
    );
  }
}

Future<ProviderContainer> _pump(
  WidgetTester tester,
  FakeHomeStore store, {
  double width = 700,
  Widget Function(Widget chips)? wrap,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = Size(width, 800);
  addTearDown(tester.view.reset);
  late ProviderContainer container;
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        homeStoreProvider.overrideWithValue(store),
        homeClockProvider.overrideWithValue(() => DateTime(2026, 12, 9, 12)),
        historyClockProvider.overrideWithValue(() => DateTime(2026, 12, 9, 12)),
      ],
      child: MaterialApp(
        theme: buildKanaruTheme(brightness: Brightness.light),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        home: Scaffold(
          body: Builder(
            builder: (context) {
              container = ProviderScope.containerOf(context);
              return wrap == null ? const _Page() : wrap(const _Page());
            },
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return container;
}

/// Taps the chip with [label], scrolling the row to it first: the test font is
/// wide, so the row never fits.
Future<void> _tapChip(WidgetTester tester, String label) async {
  final chip = find.widgetWithText(KChip, label);
  await tester.ensureVisible(chip);
  await tester.pumpAndSettle();
  await tester.tap(chip);
  await tester.pumpAndSettle();
}

KChip _chip(WidgetTester tester, String label) =>
    tester.widget<KChip>(find.widgetWithText(KChip, label));

Finder _day(int month, int day) =>
    find.byKey(historyDayCellKey(DateTime(2026, month, day)));

void main() {
  late FakeHomeStore store;

  setUp(() {
    store = FakeHomeStore()
      ..bounds = (
        first: DateTime(2026, 10, 1, 9).millisecondsSinceEpoch,
        last: DateTime(2026, 12, 8, 9).millisecondsSinceEpoch,
      );
  });
  tearDown(() => store.close());

  testWidgets('six dense chips, five presets and Tuỳ chọn…, in order', (
    tester,
  ) async {
    await _pump(tester, store);
    final labels = [
      for (final c in tester.widgetList<KChip>(find.byType(KChip)))
        (c.label as Text).data,
    ];
    expect(labels, [
      '1 ngày',
      '3 ngày',
      '7 ngày',
      '30 ngày',
      'Tất cả',
      'Tuỳ chọn…',
    ]);
    // Every chip is the one text chip size (40 on the touch shell).
    for (final c in find.byType(KChip).evaluate()) {
      expect(tester.getSize(find.byWidget(c.widget)).height, 40);
    }
  });

  testWidgets('the group has its label and the chosen chip is selected', (
    tester,
  ) async {
    final handle = tester.ensureSemantics();
    await _pump(tester, store);
    expect(find.bySemanticsLabel('Khoảng thời gian'), findsOneWidget);
    expect(
      tester
          .getSemantics(find.widgetWithText(KChip, '7 ngày'))
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      Tristate.isTrue,
    );
    expect(
      tester
          .getSemantics(find.widgetWithText(KChip, '3 ngày'))
          .getSemanticsData()
          .flagsCollection
          .isSelected,
      Tristate.isFalse,
    );
    handle.dispose();
  });

  testWidgets('tapping a preset picks it', (tester) async {
    final c = await _pump(tester, store);
    await _tapChip(tester, '30 ngày');
    expect(
      c.read(addedWindowChoiceProvider).picked,
      const HomeAddedPreset(HomeAddedWindow.day30),
    );
    expect(_chip(tester, '30 ngày').selected, isTrue);
    expect(_chip(tester, '7 ngày').selected, isFalse);
  });

  testWidgets('Tuỳ chọn… opens the dialog; Huỷ keeps the chip', (tester) async {
    final c = await _pump(tester, store);
    await _tapChip(tester, 'Tuỳ chọn…');
    expect(find.byType(HistoryRangePicker), findsOneWidget);
    await tester.tap(find.text('Huỷ'));
    await tester.pumpAndSettle();
    expect(find.byType(HistoryRangePicker), findsNothing);
    expect(c.read(addedWindowChoiceProvider).picked, isNull);
    expect(_chip(tester, '7 ngày').selected, isTrue);
    expect(find.text('Tuỳ chọn…'), findsOneWidget);
  });

  Future<void> pickRange(WidgetTester tester) async {
    await _tapChip(tester, 'Tuỳ chọn…');
    await tester.tap(_day(12, 1));
    await tester.pumpAndSettle();
    await tester.tap(_day(12, 3));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu'));
    await tester.pumpAndSettle();
  }

  testWidgets('Lưu picks the range and the chip shows its dates', (
    tester,
  ) async {
    final c = await _pump(tester, store);
    await pickRange(tester);
    expect(
      c.read(addedWindowChoiceProvider).picked,
      HomeAddedRange(DateTime(2026, 12, 1), DateTime(2026, 12, 3)),
    );
    expect(find.text('01/12 – 03/12/2026'), findsOneWidget);
    expect(_chip(tester, '01/12 – 03/12/2026').selected, isTrue);
    expect(find.text('Tuỳ chọn…'), findsNothing);
    expect(_chip(tester, '7 ngày').selected, isFalse);
  });

  testWidgets('another preset gives the label back, the range stays preset '
      'in the dialog', (tester) async {
    final c = await _pump(tester, store);
    await pickRange(tester);
    await _tapChip(tester, '3 ngày');
    expect(find.text('Tuỳ chọn…'), findsOneWidget);
    expect(_chip(tester, '3 ngày').selected, isTrue);
    expect(
      c.read(addedWindowChoiceProvider).lastRange,
      HomeAddedRange(DateTime(2026, 12, 1), DateTime(2026, 12, 3)),
    );
    await _tapChip(tester, 'Tuỳ chọn…');
    // The remembered range is chosen again: the header shows it.
    expect(find.text('01/12 – 03/12/2026'), findsOneWidget);
    await tester.tap(find.text('Huỷ'));
    await tester.pumpAndSettle();
  });

  testWidgets('a chosen range opens the dialog on itself', (tester) async {
    await _pump(tester, store);
    await pickRange(tester);
    await _tapChip(tester, '01/12 – 03/12/2026');
    expect(find.byType(HistoryRangePicker), findsOneWidget);
    expect(find.text('01/12 – 03/12/2026'), findsNWidgets(2));
  });

  testWidgets('no library song: the chip is off and opens nothing', (
    tester,
  ) async {
    store.bounds = null;
    await _pump(tester, store);
    expect(_chip(tester, 'Tuỳ chọn…').enabled, isFalse);
    await _tapChip(tester, 'Tuỳ chọn…');
    expect(find.byType(HistoryRangePicker), findsNothing);
    // The presets still work.
    await _tapChip(tester, 'Tất cả');
    expect(_chip(tester, 'Tất cả').selected, isTrue);
  });

  testWidgets('a narrow row scrolls sideways and keeps one line', (
    tester,
  ) async {
    await _pump(tester, store, width: 220);
    expect(tester.takeException(), isNull);
    final tops = {
      for (var i = 0; i < 6; i++)
        tester.getTopLeft(find.byType(KChip).at(i)).dy,
    };
    expect(tops, hasLength(1));
  });

  testWidgets('the chips never scroll the page they sit in', (tester) async {
    final page = ScrollController();
    addTearDown(page.dispose);
    final c = await _pump(
      tester,
      store,
      wrap: (chips) => SingleChildScrollView(
        controller: page,
        child: Column(children: [const SizedBox(height: 1500), chips]),
      ),
    );
    expect(page.offset, 0, reason: 'opening must not scroll the page');
    c
        .read(addedWindowChoiceProvider.notifier)
        .choose(HomeAddedRange(DateTime(2026, 12, 1), DateTime(2026, 12, 3)));
    await tester.pumpAndSettle();
    expect(page.offset, 0, reason: 'a pick must not scroll the page');
  });

  testWidgets('a chosen range chip is brought into view in a narrow row', (
    tester,
  ) async {
    final c = await _pump(tester, store, width: 220);
    final label = find.widgetWithText(KChip, 'Tuỳ chọn…');
    expect(tester.getRect(label).right, greaterThan(220));
    c
        .read(addedWindowChoiceProvider.notifier)
        .choose(HomeAddedRange(DateTime(2026, 12, 1), DateTime(2026, 12, 3)));
    await tester.pumpAndSettle();
    final chip = find.widgetWithText(KChip, '01/12 – 03/12/2026');
    final rect = tester.getRect(chip);
    // The test font is wide: the chip is wider than the row, so it is
    // centred in view (its middle is on screen).
    expect(rect.center.dx, inInclusiveRange(0, 220));
  });
}
