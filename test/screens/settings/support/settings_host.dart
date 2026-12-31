import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/platform/domain/media_permissions.dart';
import 'package:hilody/src/platform/state/media_permissions_provider.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/stream_store_provider.dart';
import 'package:hilody/src/screens/settings/settings_routes.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/memory_settings_store.dart';
import '../../plugins/support/plugin_fixtures.dart';
import 'fake_stream_cache.dart';

class _FakePermissions implements MediaPermissions {
  _FakePermissions(this.state);
  final MediaPermissionState state;

  @override
  Future<MediaPermissionState> status() async => state;
  @override
  Future<MediaPermissionState> requestAudio() async => state;
  @override
  Future<MediaPermissionState> requestImages() async => state;
  @override
  Future<bool> openSettings() async => false;
}

/// What a Settings page test holds on to.
class SettingsHarness {
  SettingsHarness(this.container, this.store, this.router);

  final ProviderContainer container;
  final MemorySettingsStore store;
  final GoRouter router;
}

/// Pumps the Settings routes at [location] on a window of [size], with an
/// in-memory store and a registry that holds [registry].
Future<SettingsHarness> pumpSettings(
  WidgetTester tester, {
  String location = SettingsPaths.root,
  Size size = const Size(400, 800),
  double textScale = 1,

  /// The app language (the screenshot tests run in Vietnamese).
  Locale locale = const Locale('en'),
  MediaPermissionState permission = const MediaPermissionState.notApplicable(),
  ExtensionRegistry? registry,
  List<Override> overrides = const [],
  ThemeData? theme,

  /// False when [overrides] bring their own `mediaPermissionsProvider`.
  bool fakePermissions = true,

  /// Puts a [Scaffold] under the router, as the shells do (snack bars need
  /// one).
  bool scaffold = false,

  /// Puts the Settings pages in their own navigator below the root one, as
  /// the app shells do: a menu or dialog then outlives a route change.
  bool shell = false,

  /// Wraps the Settings navigator, as the app shell does; implies [shell].
  Widget Function(Widget child)? shellWrap,

  /// The page at `/`, for tests that start elsewhere and navigate.
  Widget home = const SizedBox.shrink(),

  /// Platform asks for reduced motion.
  bool reduceMotion = false,

  /// Replaces the plugin store's data with an empty one (the root page reads
  /// it for its dot). False when [overrides] bring their own.
  bool quietPlugins = true,

  /// Replaces the stream cache with an empty one that touches no disk. False
  /// when [overrides] bring their own.
  bool quietStreamCache = true,

  /// Replaces the in-memory store (a test that needs writes to fail).
  MemorySettingsStore? store,

  /// False when something on the page never stops moving (the preview clock
  /// with animations on).
  bool settle = true,
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  store ??= MemorySettingsStore();
  final container = ProviderContainer(
    overrides: [
      settingsStoreProvider.overrideWithValue(store),
      nativeVersionsProvider.overrideWithValue('bridge 0.1.0, media 0.1.0'),
      extensionRegistryProvider.overrideWithValue(
        registry ?? ExtensionRegistry(),
      ),
      if (fakePermissions)
        mediaPermissionsProvider.overrideWithValue(
          _FakePermissions(permission),
        ),
      if (quietPlugins) ...quietPluginOverrides(),
      if (quietStreamCache)
        streamCacheStorageProvider.overrideWithValue(FakeStreamCache()),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  final router = GoRouter(
    initialLocation: location,
    routes: [
      GoRoute(path: '/', builder: (_, _) => home),
      if (shell || shellWrap != null)
        ShellRoute(
          builder: (_, _, child) => shellWrap?.call(child) ?? child,
          routes: [buildSettingsRoute()],
        )
      else
        buildSettingsRoute(),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: theme ?? buildHilodyTheme(brightness: Brightness.light),
        darkTheme: buildHilodyTheme(brightness: Brightness.dark),
        locale: locale,
        localizationsDelegates: locale.languageCode == 'en'
            ? AppLocalizations.localizationsDelegates
            : [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(
            textScaler: TextScaler.linear(textScale),
            disableAnimations: reduceMotion,
          ),
          child: scaffold ? Scaffold(body: child) : child!,
        ),
        routerConfig: router,
      ),
    ),
  );
  // Non-English date data of the Material delegate loads outside fake async.
  if (locale.languageCode != 'en') {
    await tester.runAsync(() => Future<void>.delayed(Duration.zero));
  }
  if (settle) await tester.pumpAndSettle();
  return SettingsHarness(container, store, router);
}
