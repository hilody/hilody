import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/library/state/favorites_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/online/data/run/online_browse_client.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/actions/online_copy_link.dart';
import 'package:kanaru/src/online/state/actions/online_favorite.dart';
import 'package:kanaru/src/online/state/actions/online_save_playlist.dart';
import 'package:kanaru/src/online/state/online_browse_providers.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/online/state/search/online_play.dart';
import 'package:kanaru/src/online/ui/detail/online_detail_routes.dart';
import 'package:kanaru/src/online/ui/online_root/online_source_root.dart';
import 'package:kanaru/src/online/state/actions/online_favorite_locators_provider.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';
import 'package:kanaru/src/online/ui/search/online_search_routes.dart';
import 'package:kanaru/src/platform/state/settings_providers.dart';
import 'package:kanaru/src/plugins/data/install/plugin_activity.dart';
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru/src/plugins/state/store_ops.dart'
    show pluginIconProvider;
import 'package:kanaru/src/playback/domain/now_playing.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/plugins/state/plugin_run_provider.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../test/online/ui/menus/menu_support.dart' show CountingWriter;
import '../../test/online/ui/menus/save_support.dart' show FakeSavePlaylist;
import '../../test/online/ui/online_ui_support.dart';
import '../../test/support/fake_favorites.dart';
import '../../test/support/fake_playback_commands.dart';
import '../../test/support/memory_settings_store.dart';
import 'online_detail_data.dart';
import 'online_detail_runner.dart';
import 'online_search_shots.dart';

/// Plays nothing: records what a page asks to play and publishes the card as
/// the current track, so the playing row shows its equalizer.
class PlayRecorder implements OnlinePlayAction {
  final calls = <({List<OnlineCard> cards, int tapped, bool shuffle})>[];
  final _changes = StreamController<NowPlaying>.broadcast();
  NowPlaying? _last;

  /// The player's state: the last one first (a row that starts listening
  /// after the tap still sees it), then every change.
  Stream<NowPlaying> get nowPlaying async* {
    final last = _last;
    if (last != null) yield last;
    yield* _changes.stream;
  }

  Future<void> close() => _changes.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  @override
  Future<OnlinePlayResult> playFrom(
    String installId,
    String sourceName,
    List<OnlineCard> cards,
    int tapped, {
    bool shuffle = false,
    OnlinePlayPage? page,
    void Function(Map<String, TrackId> idsByCard)? onUpserted,
  }) async {
    calls.add((cards: cards, tapped: tapped, shuffle: shuffle));
    final id = TrackId(500 + tapped);
    onUpserted?.call({cards[tapped].id: id});
    final now = NowPlaying(
      entryId: 1,
      trackId: id,
      playing: true,
      index: tapped,
      length: cards.length,
    );
    _last = now;
    _changes.add(now);
    return OnlinePlayResult.played;
  }
}

/// A favourite write that records and answers instantly.
class FavoriteRecorder implements OnlineFavoriteAction {
  final calls = <({String id, bool favorite})>[];

  @override
  Future<void> set(
    String installId,
    OnlineCard card, {
    required bool favorite,
  }) async => calls.add((id: card.id, favorite: favorite));

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// One run of the album and artist pages: the scripted source, the fakes the
/// actions write to, and the router.
class DetailRig {
  DetailRig(
    this.router,
    this.script,
    this.play,
    this.saver,
    this.favorite,
    this.clipboard,
  );

  final GoRouter router;
  final DetailScript script;
  final PlayRecorder play;
  final FakeSavePlaylist saver;
  final FavoriteRecorder favorite;
  final List<String> clipboard;

  int runs(String s) => script.runner.callsOf(sourceId, s);
}

Widget _root(BuildContext _) => const PageHeaderScope(
  trailing: [],
  rootTrailing: [],
  child: OnlineSourceRoot(),
);

/// Opens the source root of the scripted source on [shell]: its shelves are
/// where a card opens an album or artist page from.
Future<DetailRig> openDetailRig(
  WidgetTester tester,
  ShotShell shell,
  Brightness b, {
  DetailVariant variant = DetailVariant.normal,
  Completer<void>? gate,
  List<String> configMissing = const [],
  double textScale = 1,
}) async {
  await tester.pumpWidget(const SizedBox());
  final script = DetailScript(variant, gate: gate);
  final play = PlayRecorder();
  addTearDown(play.close);
  final saver = FakeSavePlaylist();
  final favorite = FavoriteRecorder();
  final clipboard = <String>[];
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          clipboard.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
  addTearDown(
    () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, null),
  );
  tester.view.physicalSize = shell.size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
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
      pluginRowsProvider.overrideWithValue(OnlineTestRows(detailScripts)),
      pluginActivityProvider.overrideWith(
        (ref) => Stream.value(const PluginActivitySnapshot()),
      ),
      pluginStreamingUnlockedProvider.overrideWithValue(true),
      pluginIconProvider.overrideWith((ref, id) async => null),
      installedPluginProvider(sourceId).overrideWithValue(AsyncData(audius())),
      pluginConfigStatusProvider.overrideWith(
        (ref, id) => ref.watch(testConfigStatus),
      ),
      if (configMissing.isNotEmpty)
        testConfigStatus.overrideWith(
          () => TestConfigStatus(configStatus(missing: configMissing)),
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
      onlineCapabilitiesProvider(
        sourceId,
      ).overrideWithValue(OnlineCapabilities.fromScripts(detailScripts.keys)),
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
        routes: [...onlineSearchRoutes(), ...onlineDetailRoutes()],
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
  return DetailRig(router, script, play, saver, favorite, clipboard);
}

/// Pushes the page of [kind] `id` the way a card tap does.
Future<void> pushDetail(
  WidgetTester tester,
  DetailRig rig,
  OnlineCardKind kind,
  String id,
  String name,
) async {
  final location = kind == OnlineCardKind.album
      ? OnlineLocations.album(sourceId, id)
      : OnlineLocations.artist(sourceId, id);
  unawaited(rig.router.push(location, extra: name));
  await tester.pump();
}
