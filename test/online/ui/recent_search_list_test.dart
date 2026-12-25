import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/domain/search_history/search_history.dart';
import 'package:hilody/src/library/state/search_history/search_history_provider.dart';
import 'package:hilody/src/online/ui/online_root/recent_search_list.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/online/ui/states/online_icons.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../support/memory_settings_store.dart';
import '../search/search_test_support.dart' show captureLogs, flat;
import 'online_ui_support.dart';

const _recent = ['Blinding Lights', 'Shape of You', 'Levitating'];

/// A history whose writes fail (the text of the error holds a query).
class _FailingWrites extends SearchHistoryNotifier {
  @override
  Future<void> set(SearchHistory value) =>
      Future.error(StateError('Shape of You'));
}

void main() {
  testWidgets('× removes, Hoàn tác restores at the same index', (tester) async {
    final h = await pumpOnline(tester, history: _recent);
    await tester.tap(iconButton(KIcons.close).at(1));
    await tester.pumpAndSettle();
    expect(h.history, ['Blinding Lights', 'Levitating']);
    expect(find.text('Đã xoá “Shape of You” khỏi lịch sử tìm'), findsOneWidget);
    await tester.tap(find.text('Hoàn tác'));
    await tester.pumpAndSettle();
    expect(h.history, _recent);
  });

  testWidgets('the ↖ and × icons are drawn at 16 x 16', (tester) async {
    await pumpOnline(tester, history: _recent);
    for (final icon in [onlineFillQueryIcon, KIcons.close]) {
      final glyph = find.descendant(
        of: iconButton(icon).first,
        matching: find.byIcon(icon),
      );
      expect(tester.getSize(glyph), const Size(16, 16));
    }
  });

  testWidgets('Xoá tất cả: cancel keeps, confirm empties', (tester) async {
    final h = await pumpOnline(tester, history: _recent);
    await tester.tap(find.text('Xoá tất cả'));
    await tester.pumpAndSettle();
    expect(find.text('Xoá mọi tìm kiếm gần đây?'), findsOneWidget);
    await tester.tap(
      find.text('Huỷ').evaluate().isNotEmpty
          ? find.text('Huỷ')
          : find.byType(TextButton).last,
    );
    await tester.pumpAndSettle();
    expect(h.history, _recent);

    await tester.tap(find.text('Xoá tất cả'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xoá tất cả').last);
    await tester.pumpAndSettle();
    expect(h.history, isEmpty);
    expect(find.text('Tìm trên Audius.'), findsOneWidget);
    expect(find.byType(KEmpty), findsOneWidget);
  });

  testWidgets('Xoá tất cả sits on the heading row, not at the bottom', (
    tester,
  ) async {
    await pumpOnline(tester, history: _recent);
    final row = find.byKey(const ValueKey('online-recent-heading'));
    expect(row, findsOneWidget);
    expect(
      find.descendant(of: row, matching: find.text('Tìm gần đây')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: row, matching: find.text('Xoá tất cả')),
      findsOneWidget,
    );
    expect(find.text('Xoá tất cả'), findsOneWidget);
    final button = tester.getRect(find.text('Xoá tất cả'));
    final lastRow = tester.getRect(find.text('Levitating'));
    expect(button.bottom, lessThan(lastRow.top));
    expect(tester.getSize(row).height, greaterThanOrEqualTo(48));
  });

  testWidgets('row semantics carry the query', (tester) async {
    final semantics = tester.ensureSemantics();
    await pumpOnline(tester, history: _recent);
    expect(
      find.bySemanticsLabel(RegExp('Điền “Levitating” vào')),
      findsOneWidget,
    );
    expect(
      find.bySemanticsLabel(RegExp('Xoá “Levitating” khỏi')),
      findsOneWidget,
    );
    expect(iconButton(onlineFillQueryIcon), findsNWidgets(3));
    semantics.dispose();
  });

  group('a failed history write', () {
    Future<void> open(WidgetTester tester) => pumpOnline(
      tester,
      history: _recent,
      overrides: [searchHistoryProvider.overrideWith(_FailingWrites.new)],
    );

    testWidgets('× is logged by type and does not throw', (tester) async {
      final logs = captureLogs();
      await open(tester);
      await tester.tap(iconButton(KIcons.close).at(1));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(flat(logs), contains('StateError'));
      expect(flat(logs), isNot(contains('Shape of You')));
    });

    testWidgets('Xoá tất cả is logged by type and does not throw', (
      tester,
    ) async {
      final logs = captureLogs();
      await open(tester);
      await tester.tap(find.text('Xoá tất cả'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Xoá tất cả').last);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(flat(logs), contains('StateError'));
    });
  });

  testWidgets('Xoá tất cả still clears when the list left the tree', (
    tester,
  ) async {
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    final store = MemorySettingsStore();
    late ProviderContainer container;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [settingsStoreProvider.overrideWithValue(store)],
        child: MaterialApp(
          theme: buildHilodyTheme(brightness: Brightness.light),
          locale: const Locale('vi'),
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          home: Scaffold(
            body: ValueListenableBuilder(
              valueListenable: shown,
              builder: (context, visible, _) {
                container = ProviderScope.containerOf(context);
                return visible
                    ? RecentSearchList(
                        sourceName: 'x',
                        onOpen: (_) {},
                        onFill: (_) {},
                      )
                    : const SizedBox();
              },
            ),
          ),
        ),
      ),
    );
    await container.read(searchHistoryProvider.notifier).record('Levitating');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xoá tất cả'));
    await tester.pumpAndSettle();
    expect(find.text('Xoá mọi tìm kiếm gần đây?'), findsOneWidget);
    shown.value = false;
    await tester.pump();
    expect(find.text('Xoá mọi tìm kiếm gần đây?'), findsOneWidget);
    await tester.tap(find.text('Xoá tất cả'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(container.read(searchHistoryProvider).entries, isEmpty);
  });
}
