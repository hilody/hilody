import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/tables.dart' show PluginRow;
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_card.dart';
import 'package:hilody/src/online/domain/contract/online_detail.dart';
import 'package:hilody/src/online/domain/contract/online_page.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/online_browse_providers.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/state/search/online_play.dart';
import 'package:hilody/src/online/ui/detail/detail_hint.dart';
import 'package:hilody/src/online/ui/detail/online_detail_routes.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/online/ui/see_all/online_see_all_routes.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/playback_providers.dart';
import 'package:hilody/src/plugins/data/install/plugin_activity.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_ops.dart'
    show pluginIconProvider;
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/memory_settings_store.dart';
import '../../state/detail/detail_support.dart' show FakeDetailBrowse, header;
import '../../state/browse/browse_test_support.dart' show testScripts;
import '../online_ui_support.dart'
    show
        OnlineTestRows,
        TestConfigStatus,
        audius,
        audiusInstalled,
        configStatus,
        sourceId,
        testConfigStatus;

export '../../state/detail/detail_support.dart'
    show
        FakeDetailBrowse,
        detailOk,
        header,
        listSection,
        song,
        albumCard,
        DetailCall;

/// Records what the page asks to play, shuffle included.
class DetailPlay implements OnlinePlayAction {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);

  final calls =
      <
        ({
          List<OnlineCard> cards,
          int? tapped,
          bool shuffle,
          OnlinePlayPage? page,
        })
      >[];
  Map<String, TrackId> upserted = const {};

  @override
  Future<OnlinePlayResult> playFrom(
    String installId,
    String sourceName,
    List<OnlineCard> cards,
    int? tapped, {
    bool shuffle = false,
    OnlinePlayPage? page,
    void Function(Map<String, TrackId> idsByCard)? onUpserted,
    bool Function()? cancelled,
  }) async {
    calls.add((cards: cards, tapped: tapped, shuffle: shuffle, page: page));
    onUpserted?.call(upserted);
    return OnlinePlayResult.played;
  }
}

const bothPages = OnlineCapabilities(album: true, artist: true);
const allPages = OnlineCapabilities(album: true, artist: true, playlist: true);

class DetailHarness {
  DetailHarness(this.container, this.router, this.client, this.play);

  final ProviderContainer container;
  final GoRouter router;
  final FakeDetailBrowse client;
  final DetailPlay play;

  String get location =>
      router.routerDelegate.currentConfiguration.last.matchedLocation;

  /// Answers the oldest unanswered album / artist call, waiting (a few
  /// frames) until the page has started it.
  Future<void> answer(
    WidgetTester tester,
    OnlineResult<DetailRead> result,
  ) async {
    for (var i = 0; i < 10 && client.details.every((c) => c.answered); i++) {
      await tester.pump();
    }
    client.details.firstWhere((c) => !c.answered).answer(result);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }
}

/// Pumps the album / artist routes under a stub `/online` and opens the page
/// of [id] with the fake source behind it. The test answers the plugin
/// calls through [DetailHarness.answer].
Future<DetailHarness> pumpDetail(
  WidgetTester tester, {
  OnlineCardKind kind = OnlineCardKind.album,
  String id = 'alb-1',
  String? nameHint,
  String? ownerHint,
  double width = 412,
  double height = 800,
  double textScale = 1,
  Brightness brightness = Brightness.light,
  bool disableAnimations = false,
  bool configMissing = false,
  OnlineCapabilities capabilities = bothPages,
  AsyncValue<PluginRow?>? plugin,
  List<Override> overrides = const [],
  List<RouteBase> extraRoutes = const [],
  bool open = true,
  KRowNumberStyle numberStyle = KRowNumberStyle.onCover,
  List<Widget> shellTrailing = const [],
}) async {
  tester.view.physicalSize = Size(width, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final client = FakeDetailBrowse();
  final play = DetailPlay();
  final container = ProviderContainer(
    retry: (_, _) => null,
    overrides: <Override>[
      onlineBrowseClientProvider.overrideWithValue(client),
      onlinePlayActionProvider.overrideWithValue(play),
      nowPlayingProvider.overrideWith((ref) => const Stream.empty()),
      settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
      installedPluginsProvider.overrideWith(
        (ref) => Stream.value([audiusInstalled()]),
      ),
      pluginRowsProvider.overrideWithValue(OnlineTestRows()),
      pluginActivityProvider.overrideWith(
        (ref) => Stream.value(const PluginActivitySnapshot()),
      ),
      pluginStreamingUnlockedProvider.overrideWithValue(true),
      pluginIconProvider.overrideWith((ref, id) async => null),
      installedPluginProvider(sourceId)
          .overrideWithValue(plugin ?? AsyncData(audius())),
      onlineSourceScriptsProvider(sourceId)
          .overrideWith((ref) => ref.watch(testScripts)),
      pluginConfigStatusProvider.overrideWith(
        (ref, id) => ref.watch(testConfigStatus),
      ),
      if (configMissing)
        testConfigStatus.overrideWith(
          () => TestConfigStatus(configStatus(missing: ['API key'])),
        ),
      onlineCapabilitiesProvider(sourceId).overrideWithValue(capabilities),
      ...overrides,
    ],
  );
  addTearDown(container.dispose);
  final router = GoRouter(
    initialLocation: '/online',
    routes: [
      GoRoute(
        path: '/online',
        builder: (_, _) => const Text('online stub'),
        routes: [...onlineDetailRoutes(), ...onlineSeeAllRoutes()],
      ),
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
          child: KRowNumberStyleScope(
            style: numberStyle,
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
        ),
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  if (open) {
    final location = switch (kind) {
      OnlineCardKind.album => OnlineLocations.album(sourceId, id),
      OnlineCardKind.playlist => OnlineLocations.playlist(sourceId, id),
      _ => OnlineLocations.artist(sourceId, id),
    };
    // A card hint carries the owner; a bare name is the artist chip's push.
    final extra = ownerHint == null
        ? nameHint
        : DetailHint(title: nameHint ?? '', owner: ownerHint);
    unawaited(router.push(location, extra: extra));
    await tester.pump();
    // The page slides in.
    await tester.pump(const Duration(seconds: 1));
  }
  return DetailHarness(container, router, client, play);
}

OnlineResult<DetailRead> answerWith({
  DetailHeader head = header,
  List<OnlineCard> tracks = const [],
  List<PageSection> sections = const [],
  String? next,
}) => OnlineOk(
  DetailRead(
    OnlineDetail(header: head, tracks: tracks, sections: sections, next: next),
  ),
);

/// A track card with a length and a title like a real album track.
OnlineCard albumSong(
  int i, {
  bool lyrics = false,
  int? plays,
  Duration? duration = const Duration(minutes: 3),
  String? album,
  String? subtitle,
}) => OnlineCard(
  kind: OnlineCardKind.track,
  id: 't$i',
  title:
      const ['Alone Again', 'Too Late', 'Hardest To Love', 'Scared To Live'][i %
          4] +
      (i >= 4 ? ' $i' : ''),
  artist: 'The Weeknd',
  duration: duration,
  hasLyrics: lyrics,
  plays: plays,
  album: album == null ? null : CardRef(name: album),
  subtitle: subtitle,
);

Future<void> key(WidgetTester tester, LogicalKeyboardKey k) async {
  await tester.sendKeyEvent(k);
  await tester.pumpAndSettle();
}

/// A failed answer of kind [k].
OnlineResult<DetailRead> failedWith(OnlineFailureKind k) =>
    OnlineFailed(OnlineFailure(k));
