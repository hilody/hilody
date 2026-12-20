import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/extension/state/extension_providers.dart';
import 'package:hilody/src/extension/state/extension_registry.dart';
import 'package:hilody/src/library/domain/info/song_details.dart';
import 'package:hilody/src/library/domain/membership/library_membership.dart';
import 'package:hilody/src/library/state/favorites_providers.dart';
import 'package:hilody/src/library/state/membership/membership_providers.dart';
import 'package:hilody/src/library/state/info/song_details_providers.dart';
import 'package:hilody/src/library/ui/info/open_song_info.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/platform/state/file_manager_provider.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/fake_favorites.dart';
import '../../../support/memory_settings_store.dart';
import '../menus/menu_fakes.dart';
import '../menus/menu_fixtures.dart';

/// The info route over a plain app: details, favorites and the settings are
/// fed by the test.
class InfoHarness {
  InfoHarness._(this.fileManager);

  final details = StreamController<SongDetails?>();
  final favoriteIds = StreamController<Set<TrackId>>();
  final favorites = FakeFavorites(set: true);
  final settings = MemorySettingsStore();
  final FakeFileManager fileManager;
  final registry = ExtensionRegistry();
  Future<void>? opened;

  /// Set when the app runs on a router: the pages pushed from the info, as
  /// `location` and the `extra` they were given.
  GoRouter? router;
  final pushed = <(String, Object?)>[];
}

/// Pumps an app with an "open" button and opens the info of
/// `trackInfo(id: 7)`. [initial] is emitted at once; null emits nothing (the
/// loading state). [textScale] and [still] set the platform's text scale and
/// "remove animations".
Future<InfoHarness> pumpInfo(
  WidgetTester tester, {
  SongDetails? initial,
  Size size = const Size(390, 2600),
  double textScale = 1,
  bool still = false,
  bool canReveal = true,
  bool openIt = true,
  List<Override> overrides = const [],
  bool routed = false,
  bool viaKeyboard = false,
  TrackInfo? info,
  String? group,
  void Function()? beforeNavigate,
  Locale? locale,
}) async {
  final h = InfoHarness._(FakeFileManager(canReveal: canReveal));
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  if (still) {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
  }
  addTearDown(() {
    tester.view.reset();
    tester.platformDispatcher.clearAllTestValues();
    unawaited(h.details.close());
    unawaited(h.favoriteIds.close());
  });
  final home = Scaffold(
    body: Builder(
      builder: (context) => Center(
        child: TextButton(
          onPressed: () => h.opened = openSongInfo(
            context,
            info ?? trackInfo(id: 7),
            viaKeyboard: viaKeyboard,
            group: group,
            beforeNavigate: beforeNavigate,
          ),
          child: const Text('open'),
        ),
      ),
    ),
  );
  final theme = buildHilodyTheme(brightness: Brightness.light);
  if (routed) {
    // Every page but the home is the probe: it records where it was pushed
    // and what it was given.
    h.router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => home),
        for (final path in const [
          '/online/source/:i/artist/:id',
          '/online/source/:i/album/:id',
          '/settings/plugins/p/:i',
          '/library/genres/:g',
        ])
          GoRoute(
            path: path,
            builder: (_, state) {
              h.pushed.add((state.uri.toString(), state.extra));
              return const Scaffold(body: Text('probe'));
            },
          ),
      ],
      errorBuilder: (_, state) {
        h.pushed.add((state.uri.toString(), state.extra));
        return const Scaffold(body: Text('probe'));
      },
    );
    addTearDown(h.router!.dispose);
  }
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        songDetailsProvider.overrideWith((ref, id) => h.details.stream),
        favoriteTrackIdsProvider.overrideWith((ref) => h.favoriteIds.stream),
        favoritesControllerProvider.overrideWithValue(h.favorites),
        libraryMembershipProvider.overrideWithValue(_LocalMembership()),
        settingsStoreProvider.overrideWithValue(h.settings),
        extensionRegistryProvider.overrideWithValue(h.registry),
        fileManagerProvider.overrideWithValue(h.fileManager),
        ...overrides,
      ],
      child: routed
          ? MaterialApp.router(
              locale: locale,
              theme: theme,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              routerConfig: h.router,
            )
          : MaterialApp(
              locale: locale,
              theme: theme,
              localizationsDelegates: const [
                AppLocalizations.delegate,
                ...GlobalMaterialLocalizations.delegates,
              ],
              supportedLocales: AppLocalizations.supportedLocales,
              home: home,
            ),
    ),
  );
  if (openIt) {
    await tester.tap(find.text('open'));
    await tester.pump();
    if (initial != null) h.details.add(initial);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }
  return h;
}

/// Finder of a [KTextLink] by its text.

class _LocalMembership implements LibraryMembership {
  @override
  Future<MembershipImpact> impactOf(Iterable<TrackId> ids) async =>
      MembershipImpact(
        localIds: ids.toSet(),
        remoteIds: const {},
        remoteInLibrary: const {},
        favoriteRemote: const {},
        playlistsByTrack: const {},
      );

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Finder link(String text) => find.byWidgetPredicate(
  (w) => w is KTextLink && w.text == text,
  description: 'link "$text"',
);
