import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/database/tables.dart';
import 'package:kanaru/src/library/state/search_history/search_history_provider.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/search/online_search_controller.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/state/search/suggest_controller.dart';
import 'package:kanaru/src/online/ui/search/online_search_routes.dart';
import 'package:kanaru/src/plugins/data/install/plugin_activity.dart';
import 'package:kanaru/src/plugins/data/store/plugin_rows.dart';
import 'package:kanaru/src/plugins/domain/package/plugin_manifest.dart';
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart';
import 'package:kanaru/src/plugins/state/store_ops.dart'
    show pluginIconProvider;
import 'package:kanaru/src/online/ui/states/online_clock.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/plugins/data/store/plugin_config_values.dart';
import 'package:kanaru/src/plugins/domain/config/config_field.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugins/domain/plugin_test_support.dart';
import '../../screens/plugins/support/page_fixtures.dart';
import 'fake_search.dart';
import '../../support/memory_settings_store.dart';

const sourceId = 'id-demo';
const stubText = 'online stub page';

/// What the fake plugin offers; null until a test sets it (row not loaded).
final testCapabilities =
    NotifierProvider<TestCapabilities, OnlineCapabilities?>(
      TestCapabilities.new,
    );

class TestCapabilities extends Notifier<OnlineCapabilities?> {
  @override
  OnlineCapabilities? build() => const OnlineCapabilities(autocomplete: true);

  void set(OnlineCapabilities? v) => state = v;
}

/// Stand-ins for the plugin pages the failure strips lead to.
List<RouteBase> pluginPageRoutes() => [
  GoRoute(
    path: '/settings/plugins',
    builder: (_, _) => const Text('plugin store'),
    routes: [
      GoRoute(
        path: 'p/:id',
        builder: (_, s) => Text('plugin page ${s.pathParameters['id']}'),
      ),
    ],
  ),
];

/// What the plugin's config status answers; a test changes it with [set].
final testConfigStatus =
    NotifierProvider<TestConfigStatus, AsyncValue<PluginConfigStatus?>>(
      TestConfigStatus.new,
    );

class TestConfigStatus extends Notifier<AsyncValue<PluginConfigStatus?>> {
  TestConfigStatus([PluginConfigStatus? initial]) : _initial = initial;

  final PluginConfigStatus? _initial;

  @override
  AsyncValue<PluginConfigStatus?> build() =>
      AsyncData(_initial ?? configStatus());

  void set(AsyncValue<PluginConfigStatus?> v) => state = v;
}

/// The status of the test plugin: ready when [missing] is empty. [data] lets
/// a test show a settings change.
PluginConfigStatus configStatus({
  List<String> missing = const [],
  PluginConfigData data = const PluginConfigData(),
}) => PluginConfigStatus(
  row: audius(),
  manifest: null,
  data: data,
  missingRequired: [
    for (final t in missing) InputField(key: t, title: t, required: true),
  ],
);

/// A [SuggestController] that records its calls and answers [answers] for
/// any non-blank text.
class FakeSuggest extends SuggestController {
  FakeSuggest([this.answers = const []]) : super(sourceId);

  List<String> answers;
  final typedLog = <String>[];
  int submits = 0;

  @override
  List<String> build() => const [];

  @override
  void typed(String text) {
    typedLog.add(text);
    state = text.trim().isEmpty ? const [] : answers;
  }

  @override
  void submitted() => submits++;
}

/// Manifests by install id for the sources list; every source parses and
/// offers search and stream.
class OnlineTestRows extends Fake implements PluginRows {
  OnlineTestRows([Map<String, Object?>? script])
    : _script = script ?? {'search': 's.js', 'stream': 't.js'};

  final Map<String, Object?> _script;

  @override
  PluginManifest? manifestOf(PluginRow row) =>
      parseOk(streamingManifest(script: _script));
}

/// The fake source as an installed row (install id [sourceId]).
PluginRow audiusInstalled() => audius().copyWith(installId: sourceId);

PluginRow audius() => pageRow(name: 'Audius', kind: 'streaming');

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
  List<String> configMissing = const [],
  Map<String, Object?> store = const {},
  Stream<List<PluginRow>>? installed,
  Stream<PluginActivitySnapshot>? activity,
  bool unlocked = true,
  MemorySettingsStore? settings,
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
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  final router = GoRouter(
    initialLocation: '/online',
    routes: [
      GoRoute(
        path: '/online',
        builder: (context, _) =>
            rootBody?.call(context) ?? const Text(stubText),
        routes: onlineSearchRoutes(),
      ),
      ...extraRoutes,
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: buildKanaruTheme(brightness: brightness),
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
          child: Scaffold(body: child),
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
