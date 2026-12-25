import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/hilody.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/online/data/run/ai_run_options.dart';
import 'package:hilody/src/online/domain/contract/declared_scripts.dart';
import 'package:hilody/src/online/domain/contract/online_capabilities.dart';
import 'package:hilody/src/online/domain/contract/online_detail.dart';
import 'package:hilody/src/online/online_extension.dart';
import 'package:hilody/src/online/domain/failure/online_failure.dart';
import 'package:hilody/src/online/state/online_browse_providers.dart';
import 'package:hilody/src/online/state/online_data_providers.dart';
import 'package:hilody/src/online/state/source/online_sources_provider.dart';
import 'package:hilody/src/library/ui/playlists/playlist_page.dart';
import 'package:hilody/src/online/ui/detail/online_album_page.dart';
import 'package:hilody/src/online/ui/detail/online_artist_page.dart';
import 'package:hilody/src/online/ui/detail/online_detail_routes.dart';
import 'package:hilody/src/online/ui/genre/online_genre_routes.dart';
import 'package:hilody/src/online/ui/search/online_locations.dart';
import 'package:hilody/src/online/ui/search/online_source_gate.dart';
import 'package:hilody/src/online/ui/search/online_search_routes.dart';
import 'package:hilody/src/online/ui/see_all/online_see_all_routes.dart';
import 'package:hilody/src/plugins/data/install/plugin_activity.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/state/plugin_actions_provider.dart';
import 'package:hilody/src/plugins/state/plugin_store_providers.dart';
import 'package:hilody/src/plugins/state/store_ops.dart'
    show pluginIconProvider;
import 'package:hilody/src/router/state/router_provider.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../online/state/detail/detail_support.dart'
    show FakeDetailBrowse, detailOk, testScripts;
import '../online/ui/online_ui_support.dart'
    show OnlineTestRows, audiusInstalled, sourceId, testConfigStatus;
import '../support/app_harness.dart';
import '../support/bottom_bar_finders.dart';
import '../support/icon_button_finders.dart';

export '../online/ui/online_ui_support.dart' show sourceId;

const onlineRootText = 'online root page';

/// A stand-in for Now Playing: a top-level page on the root navigator, above
/// the shell, like the real one (which leaves by itself when nothing plays).
const coverPagePath = '/cover-page';
const coverPageText = 'a page above the shell';

/// Answers every album, playlist and artist call at once.
class InstantBrowse extends FakeDetailBrowse {
  @override
  Future<OnlineResult<DetailRead>> album(
    DeclaredScripts scripts,
    String id, {
    String? next,
    String? albumTitle,
    required RunCancel cancel,
    AiRunOptions? aiOptions,
  }) async => detailOk(tracks: ['1']);

  @override
  Future<OnlineResult<DetailRead>> playlist(
    DeclaredScripts scripts,
    String id, {
    String? next,
    required RunCancel cancel,
    AiRunOptions? aiOptions,
  }) async => detailOk(tracks: ['1']);

  @override
  Future<OnlineResult<DetailRead>> artist(
    DeclaredScripts scripts,
    String id, {
    String? next,
    required RunCancel cancel,
    AiRunOptions? aiOptions,
  }) async => detailOk(tracks: ['1']);
}

/// The Trực tuyến tab with its real pages below `/online` and a plain root.
class _OnlineTab implements HilodyExtension {
  const _OnlineTab({required this.gatedRoot});

  /// The root page is behind the source gate, like the source's own root.
  final bool gatedRoot;

  @override
  String get id => 'online';

  @override
  void register(ExtensionRegistry r) {
    r
      ..addNavItem(
        NavItem(
          id: 'online',
          path: '/online',
          icon: KIcons.online,
          selectedIcon: KIcons.onlineSelected,
          label: (c) => AppLocalizations.of(c).navOnline,
          order: 20,
          mobileOrder: 50,
        ),
      )
      ..addRoute(
        GoRoute(
          path: coverPagePath,
          builder: (_, _) => const Scaffold(body: Text(coverPageText)),
        ),
      )
      ..addRoute(
        GoRoute(
          path: '/online',
          builder: (_, _) => gatedRoot
              ? OnlineSourceGate(
                  installId: sourceId,
                  builder: (_, _) => const Scaffold(body: Text(onlineRootText)),
                )
              : const Scaffold(body: Text(onlineRootText)),
          routes: [
            ...onlineSearchRoutes(),
            ...onlineDetailRoutes(),
            ...onlineSeeAllRoutes(),
            ...onlineGenreRoutes(),
          ],
        ),
      );
  }
}

class _TestLocked extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool v) => state = v;
}

final _testLocked = NotifierProvider<_TestLocked, bool>(_TestLocked.new);

/// The real app (every built-in tab, the real router and shell) with the
/// Trực tuyến tab's pages over a fake plugin the test installs and removes.
class OverTabsRig {
  OverTabsRig._(this.tester, this.container, this._feed, this.wide);

  final WidgetTester tester;
  final ProviderContainer container;
  final StreamController<List<PluginRow>> _feed;
  final bool wide;

  GoRouter get router => container.read(routerProvider);

  /// The base location of the router (pushed pages do not change it).
  String get base => router.routerDelegate.currentConfiguration.uri.path;

  /// Pages pushed over the base location, outermost first (every navigator).
  List<String> get pushed {
    final out = <String>[];
    void walk(List<RouteMatchBase> matches) {
      for (final m in matches) {
        if (m is ImperativeRouteMatch) out.add(m.matches.uri.path);
        if (m is ShellRouteMatch) walk(m.matches);
      }
    }

    walk(router.routerDelegate.currentConfiguration.matches);
    return out;
  }

  Future<void> go(String location) async {
    router.go(location);
    await tester.pumpAndSettle();
  }

  /// Opens [location] like a "Go to artist" row: a push.
  Future<void> push(String location, {Object? extra}) async {
    unawaited(router.push<void>(location, extra: extra));
    await tester.pumpAndSettle();
  }

  Future<void> pushArtist([String id = 'art-1']) =>
      push(OnlineLocations.artist(sourceId, id), extra: 'The Weeknd');

  Future<void> pushAlbum([String id = 'alb-1']) =>
      push(OnlineLocations.album(sourceId, id), extra: 'After Hours');

  /// The plugin goes (Settings removed it) or comes back.
  Future<void> setInstalled(bool installed) async {
    _feed.add([if (installed) audiusInstalled()]);
    await tester.pumpAndSettle();
  }

  /// Like [setInstalled], but one frame only: a running gesture keeps
  /// animations going, so settling would never end.
  Future<void> setInstalledNoSettle(bool installed) async {
    _feed.add([if (installed) audiusInstalled()]);
    await tester.pump();
  }

  Future<void> setLocked(bool locked) async {
    container.read(_testLocked.notifier).set(locked);
    await tester.pumpAndSettle();
  }

  /// Like [setLocked], one frame only (see [setInstalledNoSettle]).
  Future<void> setLockedNoSettle(bool locked) async {
    container.read(_testLocked.notifier).set(locked);
    await tester.pump();
  }

  /// Back as the user does it: the system Back on the phone, the top bar's
  /// Back button on the desktop.
  Future<void> back() async {
    if (wide) {
      await tester.tap(byIconButton('Back').first);
    } else {
      await tester.binding.handlePopRoute();
    }
    await tester.pumpAndSettle();
  }

  /// Goes to another tab, keeping the page of this one stacked there.
  Future<void> leaveTab() => go('/');

  /// Comes back to the Playlists tab the way the user does: its bar button
  /// (phone) or its sidebar row (desktop). That keeps the pages stacked in it.
  Future<void> returnToPlaylists() async {
    await tester.tap(
      wide ? sidebarRow('Playlists') : bottomBarButton('Playlists'),
    );
    await tester.pumpAndSettle();
  }

  Finder get favoritesPage => find.byType(PlaylistPage);
  Finder get albumPage => find.byType(OnlineAlbumPage);
  Finder get artistPage => find.byType(OnlineArtistPage);

  /// The pages that are built but not on screen (a hidden tab, under a page).
  Finder get hiddenArtistPages =>
      find.byType(OnlineArtistPage, skipOffstage: false);
  Finder get hiddenAlbumPages =>
      find.byType(OnlineAlbumPage, skipOffstage: false);
  Finder get onlineRoot => find.text(onlineRootText);
}

/// [pluginOverrides] null: the fake plugin the test installs and removes with
/// [OverTabsRig.setInstalled]. A list: it replaces that fake with real plugin
/// rows, a license and the rest the caller wires (see `song_info_support`).
/// [width] / [height] replace the default window of the shell. [browse]
/// answers the album, playlist and artist calls (default: at once, with a
/// page of songs).
Future<OverTabsRig> pumpOverTabs(
  WidgetTester tester, {
  required bool wide,
  bool installed = true,
  bool gatedRoot = false,
  double? width,
  double? height,
  List<Override>? pluginOverrides,
  List<Override> overrides = const [],
  FakeDetailBrowse? browse,
  OnlineCapabilities capabilities = const OnlineCapabilities(
    album: true,
    artist: true,
    playlist: true,
    resolve: true,
  ),
}) async {
  // The platform side of Back (the app exits on the last step).
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async => null,
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  final feed = StreamController<List<PluginRow>>.broadcast();
  addTearDown(feed.close);
  final container = await pumpHilodyApp(
    tester,
    width: width ?? (wide ? 1400 : 400),
    height: height ?? (wide ? 900 : 800),
    extensions: [
      for (final e in builtInExtensions)
        if (e is! OnlineExtension) e,
      _OnlineTab(gatedRoot: gatedRoot),
    ],
    overrides: [
      onlineBrowseClientProvider.overrideWithValue(browse ?? InstantBrowse()),
      pluginIconProvider.overrideWith((ref, id) async => null),
      ...?pluginOverrides,
      if (pluginOverrides == null)
        ..._fakePlugin(feed.stream, installed, capabilities),
      ...overrides,
    ],
  );
  return OverTabsRig._(tester, container, feed, wide);
}

/// The one fake plugin of [sourceId], installed or not, followed by [feed].
List<Override> _fakePlugin(
  Stream<List<PluginRow>> feed,
  bool installed,
  OnlineCapabilities capabilities,
) => [
  installedPluginsProvider.overrideWith((ref) async* {
    yield [if (installed) audiusInstalled()];
    yield* feed;
  }),
  pluginRowsProvider.overrideWithValue(OnlineTestRows()),
  pluginActivityProvider.overrideWith(
    (ref) => Stream.value(const PluginActivitySnapshot()),
  ),
  pluginStreamingUnlockedProvider.overrideWithValue(true),
  onlineSourceScriptsProvider(sourceId)
      .overrideWith((ref) => ref.watch(testScripts)),
  pluginConfigStatusProvider.overrideWith(
    (ref, id) => ref.watch(testConfigStatus),
  ),
  onlineCapabilitiesProvider(sourceId).overrideWithValue(capabilities),
  onlineSourceLockedProvider.overrideWith(
    (ref, id) => id == sourceId && ref.watch(_testLocked),
  ),
];

/// The sidebar row labelled [label] (desktop).
Finder sidebarRow(String label) => find.descendant(
  of: find.byKey(const ValueKey('sidebar')),
  matching: find.text(label),
);

/// Checks the sidebar row [label] is (or is not) the highlighted one. Needs
/// `tester.ensureSemantics()`.
void expectSidebarSelected(WidgetTester tester, String label, bool selected) =>
    expect(
      tester.getSemantics(sidebarRow(label)),
      isSemantics(isSelected: selected, hasSelectedState: true, isButton: true),
      reason: 'sidebar row "$label"',
    );
