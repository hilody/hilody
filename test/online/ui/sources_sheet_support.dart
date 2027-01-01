import 'dart:async';
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/data/cloud/cloud_accounts_query.dart';
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/online/state/source/online_source_prefs_provider.dart';
import 'package:hilody/src/online/ui/sheet/online_sources_sheet.dart';
import 'package:hilody/src/online/ui/states/online_clock.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/database/tables.dart' show PluginRow;
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/package/plugin_manifest.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_ops.dart'
    show pluginIconProvider;
import 'package:hilody/src/plugins/state/streaming_slot_preference.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../plugins/domain/plugin_test_support.dart';
import '../../screens/plugins/support/page_fixtures.dart';
import '../../support/cloud_kinds.dart';
import '../../support/memory_settings_store.dart';
import 'online_ui_support.dart' show configStatus, pluginPageRoutes;

/// One installed streaming plugin of a sheet test.
class TestSource {
  const TestSource(
    this.id,
    this.name, {
    this.scripts = const ['music.search', 'music.stream'],
    this.broken = false,
    this.missingField,
    this.webPage,
  });

  final String id;
  final String name;
  final List<String> scripts;

  /// The manifest does not parse.
  final bool broken;

  /// `metadata.webPage`.
  final String? webPage;

  /// A required config field with no value.
  final String? missingField;
}

/// Manifests by install id; a broken source has none.
class _Rows extends Fake implements PluginRows {
  _Rows(this.manifests);

  Map<String, PluginManifest?> manifests;

  @override
  PluginManifest? manifestOf(PluginRow row) => manifests[row.installId];
}

class _Flag extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool v) => state = v;
}

final _unlocked = NotifierProvider<_Flag, bool>(_Flag.new);

class _Missing extends Notifier<Map<String, String>> {
  @override
  Map<String, String> build() => {};

  void set(Map<String, String> v) => state = v;
}

final _missing = NotifierProvider<_Missing, Map<String, String>>(_Missing.new);

/// The fixed "now" of every sheet test.
final sheetNow = DateTime(2026, 11, 29, 20);

/// What a sheet test drives: the sources, the license and the page that
/// opened the sheet.
class SheetEnv {
  SheetEnv._(this.container, this.router, this._installed, this._rows);

  final ProviderContainer container;
  final GoRouter router;
  final StreamController<List<PluginRow>> _installed;
  final _Rows _rows;

  /// What each opened sheet returned, in order.
  final results = <SourcesSheetResult>[];

  String get location =>
      router.routerDelegate.currentConfiguration.last.matchedLocation;

  /// Where the top page is, query included (pushed pages count).
  String get locationWithQuery {
    final config = router.routerDelegate.currentConfiguration;
    final top = config.last;
    return (top is ImperativeRouteMatch ? top.matches.uri : config.uri)
        .toString();
  }

  /// The current source as the plugins setting holds it: the newest id.
  String? get current =>
      container.read(streamingSlotPreferenceProvider).firstOrNull;

  /// The recent sources, newest first.
  List<String> get recent => container.read(streamingSlotPreferenceProvider);

  /// Emits a new installed list (an install, a removal).
  Future<void> setSources(WidgetTester tester, List<TestSource> sources) async {
    _rows.manifests = _manifests(sources);
    _installed.add(_rowsOf(sources));
    container.read(_missing.notifier).set({
      for (final s in sources)
        if (s.missingField != null) s.id: s.missingField!,
    });
    await tester.pump();
  }

  /// A Pro purchase or an expiry while the sheet is open.
  Future<void> setUnlocked(WidgetTester tester, bool value) async {
    container.read(_unlocked.notifier).set(value);
    await tester.pump();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.tap(find.text('open sheet'));
    await tester.pumpAndSettle();
  }
}

Map<String, Object?> _manifest(TestSource s) {
  final manifest = streamingManifest(
    script: {for (final k in s.scripts) k: '$k.js'},
  );
  if (s.webPage case final url?) {
    (manifest['metadata']! as Map<String, Object?>)['webPage'] = url;
  }
  return manifest;
}

Map<String, PluginManifest?> _manifests(List<TestSource> sources) => {
  for (final s in sources) s.id: s.broken ? null : parseOk(_manifest(s)),
};

List<PluginRow> _rowsOf(List<TestSource> sources) => [
  for (final s in sources)
    pageRow(
      name: s.name,
      kind: 'streaming',
    ).copyWith(installId: s.id, manifestJson: jsonEncode(_manifest(s))),
];

/// Pumps a page with a button that opens the sheet, over [sources].
/// [store] seeds settings (`plugins.streamingSlot`, `online.sources`).
Future<SheetEnv> pumpSheet(
  WidgetTester tester, {
  required List<TestSource> sources,
  bool unlocked = false,
  String? preferred,
  Map<String, Object?> store = const {},
  double width = 412,
  double height = 800,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  bool disableAnimations = false,
  bool loading = false,
  List<CloudAccountView> cloudAccounts = const [],
  ExtensionRegistry? registry,
  List<Override> overrides = const [],
  List<RouteBase> extraRoutes = const [],
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final settings = MemorySettingsStore();
  for (final e in store.entries) {
    await settings.write(e.key, e.value);
  }
  if (preferred != null) {
    await settings.write('plugins.streamingSlot', [preferred]);
  }
  final installed = StreamController<List<PluginRow>>()..add(_rowsOf(sources));
  // Not awaited: a controller nobody listened to never finishes closing.
  addTearDown(() {
    unawaited(installed.close());
  });
  final rows = _Rows(_manifests(sources));
  final container = ProviderContainer(
    overrides: [
      extensionRegistryProvider.overrideWithValue(
        registry ?? testCloudRegistry,
      ),
      settingsStoreProvider.overrideWithValue(settings),
      installedPluginsProvider.overrideWith(
        (ref) => loading ? const Stream.empty() : installed.stream,
      ),
      pluginRowsProvider.overrideWithValue(rows),
      pluginActivityProvider.overrideWith((ref) => const Stream.empty()),
      pluginStreamingUnlockedProvider.overrideWith(
        (ref) => ref.watch(_unlocked),
      ),
      pluginIconProvider.overrideWith((ref, id) async => null),
      pluginConfigStatusProvider.overrideWith((ref, id) {
        final field = ref.watch(_missing)[id];
        return AsyncData(configStatus(missing: [?field]));
      }),
      onlineClockProvider.overrideWithValue(() => sheetNow),
      cloudAccountsProvider.overrideWith((ref) => Stream.value(cloudAccounts)),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  if (unlocked) container.read(_unlocked.notifier).set(true);
  container.read(_missing.notifier).set({
    for (final s in sources)
      if (s.missingField != null) s.id: s.missingField!,
  });
  late final SheetEnv env;
  final router = GoRouter(
    initialLocation: '/',
    routes: [
      GoRoute(
        path: '/',
        builder: (context, _) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () =>
                  showOnlineSourcesSheet(context).then(env.results.add),
              child: const Text('open sheet'),
            ),
          ),
        ),
      ),
      ...pluginPageRoutes(),
      ...extraRoutes,
    ],
  );
  addTearDown(router.dispose);
  env = SheetEnv._(container, router, installed, rows);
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
          child: child!,
        ),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return env;
}

/// The prefs the sheet wrote (last use, pins).
Object? prefsOf(SheetEnv env) =>
    env.container.read(onlineSourcePrefsProvider).encode();

Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
  await tester.sendKeyEvent(k);
  await tester.pumpAndSettle();
}

/// Vertical order of the rows named in [names] in the open sheet.
List<String> rowOrder(WidgetTester tester, List<String> names) {
  final tops = {for (final n in names) n: tester.getTopLeft(find.text(n)).dy};
  return (tops.keys.toList()..sort((a, b) => tops[a]!.compareTo(tops[b]!)));
}
