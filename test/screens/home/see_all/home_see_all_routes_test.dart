import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/src/library/domain/home/home_windows.dart';
import 'package:kanaru/src/library/state/home/home_see_all_list.dart';
import 'package:kanaru/src/library/state/home/home_shelf_providers.dart';
import 'package:kanaru/src/library/state/home/home_store_provider.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru/src/shell/ui/desktop_top_bar.dart';
import 'package:kanaru/src/screens/home/home_locations.dart';
import 'package:kanaru/src/screens/home/ui/added_window_chips.dart';
import 'package:kanaru/src/screens/home/ui/see_all/home_added_page.dart';
import 'package:kanaru/src/screens/home/ui/see_all/home_grid_page.dart';
import 'package:kanaru/src/screens/home/ui/see_all/home_memories_page.dart';
import 'package:kanaru/src/screens/home/ui/see_all/home_see_all_routes.dart';
import 'package:kanaru/src/screens/ui/home_page.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/home/state/fake_home_store.dart';
import '../../../support/app_harness.dart';
import '../../../support/timed_finger.dart';

Future<(ProviderContainer, FakeHomeStore)> _pump(
  WidgetTester tester, {
  double width = 400,
}) async {
  final store = FakeHomeStore()
    ..added = FakeHomeStore.ids(1, 3)
    ..memories = FakeHomeStore.ids(10, 2)
    ..albumKeys = ['a1']
    ..artistKeys = ['r1'];
  addTearDown(store.close);
  final container = await pumpKanaruApp(
    tester,
    width: width,
    overrides: [
      homeStoreProvider.overrideWithValue(store),
      homeClockProvider.overrideWithValue(() => DateTime(2026, 12, 9, 12)),
    ],
  );
  return (container, store);
}

/// A test on the app with the Home store faked. The container goes down with
/// the tree before the test ends: the Home refresh holds a cooldown timer
/// that the test binding would report as pending.
void _app(
  String name,
  Future<void> Function(WidgetTester tester, ProviderContainer container)
  body, {
  double width = 400,
  TestVariant<Object?> variant = const DefaultTestVariant(),
}) {
  testWidgets(name, variant: variant, (tester) async {
    final (container, _) = await _pump(tester, width: width);
    await body(tester, container);
    await tester.pumpWidget(const SizedBox());
    container.dispose();
    // The database streams close their zero-length timers on the next turn.
    await tester.pump(const Duration(seconds: 1));
  });
}

GoRouter _router(ProviderContainer c) => c.read(routerProvider);

String _path(ProviderContainer c) => _router(c).state.uri.toString();

void main() {
  test('the four locations match the registered paths', () {
    final paths = [for (final r in homeSeeAllRoutes()) '/${r.path}'];
    expect(paths, [
      HomeLocations.added(),
      HomeLocations.memories,
      HomeLocations.albums,
      HomeLocations.artists,
    ]);
  });

  group('each location builds its page', () {
    for (final (location, finder) in <(String, Finder)>[
      (HomeLocations.added(), find.byType(HomeAddedPage)),
      (HomeLocations.memories, find.byType(HomeMemoriesPage)),
      (HomeLocations.albums, find.byType(HomeAlbumsPage)),
      (HomeLocations.artists, find.byType(HomeArtistsPage)),
    ]) {
      _app(location, (tester, container) async {
        _router(container).go(location);
        await tester.pumpAndSettle();
        expect(finder, findsOneWidget);
        expect(_path(container), location);
      });
    }
  });

  group('the Home branch', () {
    _app('a see-all page is a child of Home: Home stays below it', (
      tester,
      container,
    ) async {
      _router(container).go(HomeLocations.memories);
      await tester.pumpAndSettle();
      expect(find.byType(HomePage, skipOffstage: false), findsOneWidget);
      expect(find.byType(HomeMemoriesPage), findsOneWidget);
    });

    _app('Back (mobile) returns to the Home root', (tester, container) async {
      _router(container).go(HomeLocations.albums);
      await tester.pumpAndSettle();
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pumpAndSettle();
      expect(_path(container), HomeLocations.root);
      expect(find.byType(HomeAlbumsPage), findsNothing);
    });

    _app('the Home item of the sidebar stays selected (desktop)', (
      tester,
      container,
    ) async {
      _router(container).go(HomeLocations.artists);
      await tester.pumpAndSettle();
      expect(find.byType(HomeArtistsPage), findsOneWidget);
      final selected = tester
          .widgetList<KNavRow>(find.byType(KNavRow))
          .where((r) => r.selected)
          .toList();
      expect(selected, hasLength(1));
    }, width: 1400);
  });

  group('the window of Mới thêm', () {
    for (final location in ['/home/added', '/home/added?window=bogus']) {
      _app('$location: the choice in force', (tester, container) async {
        _router(container).go(location);
        await tester.pumpAndSettle();
        final chips = tester.widget<AddedWindowChips>(
          find.byType(AddedWindowChips),
        );
        expect(
          chips.selected,
          container.read(effectiveAddedChoiceProvider).value,
        );
      });
    }

    _app('a valid window is the chosen chip', (tester, container) async {
      const day7 = HomeAddedPreset(HomeAddedWindow.day7);
      _router(container).go(HomeLocations.added(day7));
      await tester.pumpAndSettle();
      final chips = tester.widget<AddedWindowChips>(
        find.byType(AddedWindowChips),
      );
      expect(chips.selected, day7);
      expect(container.read(homeSeeAllAddedProvider(day7)).keys, hasLength(3));
    });

    _app('a chip pick sets the session choice and restarts the list', (
      tester,
      container,
    ) async {
      const day7 = HomeAddedPreset(HomeAddedWindow.day7);
      const day30 = HomeAddedPreset(HomeAddedWindow.day30);
      _router(container).go(HomeLocations.added(day7));
      await tester.pumpAndSettle();
      final chip = find.widgetWithText(KChip, '30 days');
      // The test font is wide: the chip row scrolls to reach it.
      await tester.ensureVisible(chip);
      await tester.pumpAndSettle();
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(container.read(addedWindowChoiceProvider).picked, day30);
      // The list is the one of the new window.
      expect(container.read(homeSeeAllAddedProvider(day30)).ready, isTrue);
      expect(
        tester.widget<AddedWindowChips>(find.byType(AddedWindowChips)).selected,
        day30,
      );
      // The location is the one the page opened with: one history entry.
      expect(_path(container), HomeLocations.added(day7));
    }, width: 1400);
  });

  group('Back', () {
    _app(
      'a drag from the edge leaves a see-all page',
      (tester, container) async {
        _router(container).go(HomeLocations.memories);
        await tester.pumpAndSettle();
        expect(find.byKey(KDetailPage.groundKey), findsOneWidget);
        final finger = await TimedFinger.down(tester, 30);
        await finger.move(300, steps: 6, ms: 16);
        await finger.up();
        await tester.pumpAndSettle();
        expect(find.byType(HomeMemoriesPage), findsNothing);
        expect(_path(container), HomeLocations.root);
        expect(tester.takeException(), isNull);
      },
      variant: TargetPlatformVariant({
        TargetPlatform.android,
        TargetPlatform.iOS,
      }),
    );

    _app('desktop history: three chip picks are one entry', (
      tester,
      container,
    ) async {
      final history = tester
          .widget<DesktopTopBar>(find.byType(DesktopTopBar))
          .history;
      _router(container)
          .go(HomeLocations.added(const HomeAddedPreset(HomeAddedWindow.day7)));
      await tester.pumpAndSettle();
      for (final label in ['30 days', 'All', '3 days']) {
        final chip = find.widgetWithText(KChip, label);
        await tester.ensureVisible(chip);
        await tester.pumpAndSettle();
        await tester.tap(chip);
        await tester.pumpAndSettle();
      }
      expect(history.canGoBack, isTrue);
      history.back();
      await tester.pumpAndSettle();
      expect(_path(container), HomeLocations.root);
      expect(history.canGoBack, isFalse);
    }, width: 1400);
  });
}
