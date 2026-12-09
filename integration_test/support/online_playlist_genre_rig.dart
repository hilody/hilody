import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/library/state/favorites_providers.dart';
import 'package:kanaru/src/online/data/run/online_browse_client.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/online/state/actions/online_copy_link.dart';
import 'package:kanaru/src/online/state/actions/online_favorite.dart';
import 'package:kanaru/src/online/state/actions/online_favorite_locators_provider.dart';
import 'package:kanaru/src/online/state/actions/online_save_playlist.dart';
import 'package:kanaru/src/online/state/online_browse_providers.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/ui/detail/online_detail_routes.dart';
import 'package:kanaru/src/online/ui/genre/online_genre_routes.dart';
import 'package:kanaru/src/online/ui/online_root/online_source_root.dart';
import 'package:kanaru/src/online/ui/search/online_search_routes.dart';
import 'package:kanaru/src/online/ui/see_all/online_see_all_routes.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/plugins/data/install/plugin_activity.dart';
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_run_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru/src/plugins/state/store_ops.dart'
    show pluginIconProvider;
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/online/ui/menus/menu_support.dart' show CountingWriter;
import '../../test/online/ui/menus/save_support.dart' show FakeSavePlaylist;
import '../../test/online/ui/online_ui_support.dart';
import '../../test/support/fake_favorites.dart';
import '../../test/support/fake_playback_commands.dart';
import '../../test/support/memory_settings_store.dart';
import 'online_detail_rig.dart' show FavoriteRecorder, PlayRecorder;
import 'online_playlist_genre_data.dart';
import 'online_playlist_genre_fixture.dart';
import 'online_search_shots.dart';

/// The scripted source, the fakes the actions write to, and the router.
class PgRig {
  PgRig(this.router, this.script, this.play, this.saver, this.favorite);

  final GoRouter router;
  final PgScript script;
  final PlayRecorder play;
  final FakeSavePlaylist saver;
  final FavoriteRecorder favorite;

  int runs(String s) => script.runs(s);

  /// Where the top page is (pushed pages count).
  String get location =>
      router.routerDelegate.currentConfiguration.last.matchedLocation;

  /// Titles of the cards the last play call was given.
  List<String> get lastQueue => [for (final c in play.calls.last.cards) c.id];
}

Widget _root(BuildContext _) => const PageHeaderScope(
  trailing: [],
  rootTrailing: [],
  child: OnlineSourceRoot(),
);

/// Opens the source root of the scripted source on [shell]. [scripted] and
/// [scripts] replace the default plugin and its manifest keys.
Future<PgRig> openPgRig(
  WidgetTester tester,
  ShotShell shell,
  Brightness b, {
  PgVariant variant = PgVariant.normal,
  Completer<void>? gate,
  double textScale = 1,
  PgScript? scripted,
  Map<String, Object?> scripts = pgScripts,
}) async {
  await tester.pumpWidget(const SizedBox());
  final script = scripted ?? PgScript(variant, gate: gate);
  final play = PlayRecorder();
  addTearDown(play.close);
  final saver = FakeSavePlaylist();
  final favorite = FavoriteRecorder();
  tester.view.physicalSize = shell.size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async => null);
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );
  final settings = MemorySettingsStore();
  await settings.write('plugins.streamingSlot', [sourceId]);
  final container = ProviderContainer(
    // No automatic retry of a failed read: its timer outlives the test.
    retry: (_, _) => null,
    overrides: <Override>[
      settingsStoreProvider.overrideWithValue(settings),
      installedPluginsProvider.overrideWith(
        (ref) => Stream.value([audiusInstalled()]),
      ),
      pluginRowsProvider.overrideWithValue(OnlineTestRows(scripts)),
      pluginActivityProvider.overrideWith(
        (ref) => Stream.value(const PluginActivitySnapshot()),
      ),
      pluginStreamingUnlockedProvider.overrideWithValue(true),
      pluginIconProvider.overrideWith((ref, id) async => null),
      installedPluginProvider(sourceId).overrideWithValue(AsyncData(audius())),
      pluginConfigStatusProvider.overrideWith(
        (ref, id) => ref.watch(testConfigStatus),
      ),
      onlineFavoriteLocatorsProvider.overrideWith(
        (ref, installId) => Stream.value(const <String>{}),
      ),
      pluginRunnerProvider.overrideWithValue(script.runner),
      // No isolate: it needs the real event loop the widget binding owns.
      onlineBrowseClientProvider.overrideWith(
        (ref) => OnlineBrowseClient(
          script.runner,
          ref.watch(onlineRunQueueProvider),
          () async => <String>{},
          run: <R>(f) async => f(),
        ),
      ),
      onlineCapabilitiesProvider(sourceId)
          .overrideWithValue(OnlineCapabilities.fromScripts(scripts.keys)),
      nowPlayingProvider.overrideWith((ref) => play.nowPlaying),
      onlinePlayActionProvider.overrideWithValue(play),
      onlineTrackWriterProvider.overrideWithValue(CountingWriter()),
      onlineFavoriteActionProvider.overrideWithValue(favorite),
      favoritesControllerProvider.overrideWithValue(FakeFavorites.recording()),
      copyableLinkProvider.overrideWith((ref, key) async => true),
      playbackCommandsProvider.overrideWithValue(FakePlaybackCommands()),
      onlineSavePlaylistProvider.overrideWithValue(saver),
    ],
  );
  addTearDown(container.dispose);
  final router = GoRouter(
    initialLocation: '/online',
    routes: [
      GoRoute(
        path: '/online',
        builder: (context, _) => _root(context),
        routes: [
          ...onlineSearchRoutes(),
          ...onlineDetailRoutes(),
          ...onlineGenreRoutes(),
          ...onlineSeeAllRoutes(),
        ],
      ),
    ],
  );
  addTearDown(router.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(
        theme: buildKanaruTheme(brightness: b),
        locale: const Locale('vi'),
        localizationsDelegates: [
          AppLocalizations.delegate,
          ...GlobalMaterialLocalizations.delegates,
        ],
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: Scaffold(body: child),
        ),
        routerConfig: router,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await fitWindow(tester, shell);
  return PgRig(router, script, play, saver, favorite);
}
