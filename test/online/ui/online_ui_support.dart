import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/library/state/search_history/search_history_provider.dart';
import 'package:hilody/src/online/state/actions/online_favorite_locators_provider.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/state/search/online_search_controller.dart';
import 'package:hilody/src/online/state/search/online_search_state.dart';
import 'package:hilody/src/online/state/search/suggest_controller.dart';
import 'package:hilody/src/online/ui/search/online_search_routes.dart';
import 'package:hilody/src/online/ui/genre/online_genre_routes.dart';
import 'package:hilody/src/online/ui/see_all/online_see_all_routes.dart';
import 'package:hilody/src/platform/state/device_id_provider.dart';
import 'package:hilody/src/plugins/data/install/plugin_activity.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/store_ops.dart'
    show pluginIconProvider;
import 'package:hilody/src/online/ui/states/online_clock.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_search.dart';
import '../../support/memory_settings_store.dart';

import 'online_ui_fakes.dart';

export 'online_ui_fakes.dart';

class OnlineHarness {
  OnlineHarness(this.container, this.router, this.suggest);

  final ProviderContainer container;
  final GoRouter router;
  final FakeSuggest suggest;

  /// Where the top page is (pushed pages count).
  String get location =>
      router.routerDelegate.currentConfiguration.last.matchedLocation;

  /// Where the top page is, query included (pushed pages count).
  String get locationWithQuery {
    final config = router.routerDelegate.currentConfiguration;
    final top = config.last;
    return (top is ImperativeRouteMatch ? top.matches.uri : config.uri)
        .toString();
  }

  List<String> get history => container.read(searchHistoryProvider).entries;
}

/// Pumps the online search routes under `/online` (whose page is a stub) and
/// opens [location]. [push] false makes [location] the first page.
Future<OnlineHarness> pumpOnline(
  WidgetTester tester, {
  String location = '/online/search/$sourceId',
  double width = 412,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  List<String> history = const [],
  List<String> suggestions = const [],
  AsyncValue<PluginRow?>? plugin,
  Override? pluginOverride,
  PluginRows? rows,
  Widget? Function(BuildContext)? rootBody,
  List<Override> overrides = const [],
  FakeSearch? search,
  bool disableAnimations = false,
  DateTime Function()? clock,
  List<RouteBase> extraRoutes = const [],
  bool shell = false,
  List<String> configMissing = const [],
  Map<String, Object?> store = const {},
  Stream<List<PluginRow>>? installed,
  Stream<PluginActivitySnapshot>? activity,
  bool unlocked = true,
  MemorySettingsStore? settings,
  List<Widget> shellTrailing = const [],
}) async {
  tester.view.physicalSize = Size(width, 800);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final settingsStore = settings ?? MemorySettingsStore();
  for (final e in store.entries) {
    await settingsStore.write(e.key, e.value);
  }
  if (history.isNotEmpty) {
    await settingsStore.write('library.searchHistory', history);
  }
  final suggest = FakeSuggest(suggestions);
  final container = ProviderContainer(
    // No automatic retry of a failed read: its timer outlives the test.
    retry: (_, _) => null,
    overrides: <Override>[
      deviceIdProvider.overrideWithValue('test-device'),
      settingsStoreProvider.overrideWithValue(settingsStore),
      // The sources list and the Free lock the root and the gate read: by
      // default the one fake source, nothing missing, Pro unlocked.
      installedPluginsProvider.overrideWith(
        (ref) => installed ?? Stream.value([audiusInstalled()]),
      ),
      pluginRowsProvider.overrideWithValue(rows ?? OnlineTestRows()),
      pluginActivityProvider.overrideWith(
        (ref) => activity ?? Stream.value(const PluginActivitySnapshot()),
      ),
      pluginStreamingUnlockedProvider.overrideWithValue(unlocked),
      pluginIconProvider.overrideWith((ref, id) async => null),
      pluginOverride ??
          installedPluginProvider(sourceId)
              .overrideWithValue(plugin ?? AsyncData(audius())),
      pluginConfigStatusProvider.overrideWith(
        (ref, id) => ref.watch(testConfigStatus),
      ),
      if (configMissing.isNotEmpty)
        testConfigStatus.overrideWith(
          () => TestConfigStatus(configStatus(missing: configMissing)),
        ),
      if (clock != null) onlineClockProvider.overrideWithValue(clock),
      suggestControllerProvider(sourceId).overrideWith(() => suggest),
      onlineCapabilitiesProvider(sourceId)
          .overrideWith((ref) => ref.watch(testCapabilities)),
      // Any results page gets a loading search unless a test supplies one.
      onlineSourceSearchProvider.overrideWith2(
        (key) => search ?? FakeSearch(const SearchLoading(), key),
      ),
      // Rows ask which songs are favourites; there is no database here.
      onlineFavoriteLocatorsProvider.overrideWith(
        (ref, installId) => Stream.value(const <String>{}),
      ),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  GoRoute online() => GoRoute(
    path: '/online',
    builder: (context, _) => rootBody?.call(context) ?? const Text(stubText),
    routes: [
      ...onlineSearchRoutes(),
      ...onlineSeeAllRoutes(),
      ...onlineGenreRoutes(),
    ],
  );
  final router = GoRouter(
    initialLocation: '/online',
    routes: [
      // Like the app: the page lives in a shell branch, so menus and dialogs
      // opened on the root navigator sit above its own navigator.
      if (shell)
        StatefulShellRoute.indexedStack(
          builder: (_, _, navigationShell) => navigationShell,
          branches: [
            StatefulShellBranch(routes: [online()]),
          ],
        )
      else
        online(),
      ...extraRoutes,
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: buildHilodyTheme(brightness: brightness),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: disableAnimations,
          ),
          child: Scaffold(
            body: shellTrailing.isEmpty
                ? child
                : PageHeaderScope(
                    trailing: shellTrailing,
                    rootTrailing: shellTrailing,
                    child: child!,
                  ),
          ),
        ),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (location != '/online') {
    unawaited(router.push(location));
    await tester.pumpAndSettle();
  }
  return OnlineHarness(container, router, suggest);
}

Finder iconButton(IconData icon) =>
    find.byWidgetPredicate((w) => w is KIconButton && w.icon == icon);

Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
  await tester.sendKeyEvent(k);
  await tester.pumpAndSettle();
}
