import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru/l10n/gen/app_localizations.dart';
import 'package:kanaru/src/library/state/favorites_providers.dart';
import 'package:kanaru/src/media/domain/track_id.dart';
import 'package:kanaru/src/online/data/tracks/online_track_writer.dart';
import 'package:kanaru/src/online/domain/contract/online_capabilities.dart';
import 'package:kanaru/src/online/domain/contract/online_card.dart';
import 'package:kanaru/src/online/state/actions/online_copy_link.dart';
import 'package:kanaru/src/online/state/actions/online_favorite.dart';
import 'package:kanaru/src/online/state/actions/online_favorite_locators_provider.dart';
import 'package:kanaru/src/online/state/online_browse_providers.dart';
import 'package:kanaru/src/online/state/online_data_providers.dart';
import 'package:kanaru/src/platform/state/link_opener_provider.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/plugins/state/plugin_store_providers.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/info/song_info_online_support.dart'
    show FakeLinkOpener;
import '../../../support/fake_favorites.dart';
import '../../../support/fake_playback_commands.dart';
import '../../state/browse/browse_test_support.dart' show testScripts;
import '../../state/detail/detail_support.dart' show FakeDetailBrowse;
import '../online_ui_support.dart' show audius, sourceId;

/// Gives every card the next track id and keeps what it was asked to write.
class CountingWriter implements OnlineTrackWriter {
  final written = <List<String>>[];

  @override
  Future<List<TrackId>> upsertCards(
    String installId,
    List<OnlineCard> cards,
  ) async {
    written.add([for (final c in cards) c.id]);
    return [for (var i = 0; i < cards.length; i++) TrackId(100 + i)];
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The favourite write of a test: records, can wait on [gate] and fail.
class FakeFavoriteAction implements OnlineFavoriteAction {
  final calls = <({String id, bool favorite})>[];
  Completer<void>? gate;
  Object? failure;

  @override
  Future<void> set(
    String installId,
    OnlineCard card, {
    required bool favorite,
  }) async {
    calls.add((id: card.id, favorite: favorite));
    await gate?.future;
    if (failure != null) throw failure!;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

/// The providers an online row or card reads, answered by fakes that count
/// what is written.
class MenuRig {
  MenuRig({
    this.capabilities = const OnlineCapabilities(album: true, artist: true),
    this.copyable = true,
    this.customWriter,
  });

  /// Replaces [writer] as the track writer when a test needs to wait or fail.
  final OnlineTrackWriter? customWriter;

  OnlineCapabilities capabilities;
  bool copyable;
  final writer = CountingWriter();
  final favoriteAction = FakeFavoriteAction();
  final favorites = FakeFavorites();
  final commands = FakePlaybackCommands();
  final client = FakeDetailBrowse();
  final clipboard = <String>[];

  /// What the open-on-source row handed to the system.
  final opener = FakeLinkOpener();

  Set<String> _favorites = {};
  final _more = StreamController<Set<String>>.broadcast();

  /// The favourite ids the source's stream says.
  void setFavorites(Set<String> ids) {
    _favorites = ids;
    _more.add(ids);
  }

  Stream<Set<String>> _stream() async* {
    yield _favorites;
    yield* _more.stream;
  }

  List<Override> get overrides => [
    installedPluginProvider(sourceId).overrideWithValue(AsyncData(audius())),
    onlineCapabilitiesProvider(sourceId).overrideWithValue(capabilities),
    onlineFavoriteLocatorsProvider(sourceId).overrideWith((ref) => _stream()),
    onlineTrackWriterProvider.overrideWithValue(customWriter ?? writer),
    onlineFavoriteActionProvider.overrideWithValue(favoriteAction),
    favoritesControllerProvider.overrideWithValue(favorites),
    copyableLinkProvider.overrideWith((ref, key) async => copyable),
    linkOpenerProvider.overrideWithValue(opener),
    playbackCommandsProvider.overrideWithValue(commands),
    nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
    onlineBrowseClientProvider.overrideWithValue(client),
    // A test can change the scripts through `testScripts` (lock, removal).
    onlineSourceScriptsProvider(sourceId)
        .overrideWith((ref) => ref.watch(testScripts)),
  ];

  /// Pumps [host] as the home page of a router that also knows the album and
  /// artist pages (stubs that print their id).
  Future<GoRouter> pump(
    WidgetTester tester,
    Widget host, {
    double width = 412,
    List<Override> extra = const [],
    List<RouteBase> routes = const [],
  }) async {
    tester.view.physicalSize = Size(width, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(_more.close);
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
    final router = GoRouter(
      routes: [
        ...routes,
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(body: host),
          routes: [
            GoRoute(
              path: 'online/source/:installId/artist/:id',
              builder: (_, s) => Text('artist page ${s.pathParameters['id']}'),
            ),
            GoRoute(
              path: 'online/source/:installId/album/:id',
              builder: (_, s) => Text('album page ${s.pathParameters['id']}'),
            ),
          ],
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [...overrides, ...extra],
        child: MaterialApp.router(
          theme: buildKanaruTheme(brightness: Brightness.light),
          localizationsDelegates: AppLocalizations.localizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }
}

/// Lets an opened menu finish loading and animate in.
Future<void> settleMenu(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 50));
  await tester.pumpAndSettle();
}
