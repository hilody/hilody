import 'dart:io';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/database/custom_covers_store.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/state/custom_cover_providers.dart';
import 'package:hilody/src/library/state/playlists/playlist_providers.dart';
import 'package:hilody/src/platform/domain/settings_store.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_ui/hilody_ui.dart' show KDetailPage, buildHilodyTheme;
import 'package:material_ui/material_ui.dart';

import '../../../../support/async_settle.dart';
import '../../../../support/fake_cover_importer.dart';
import '../../../../support/memory_settings_store.dart';
import '../../../playlists/support/playlist_fixtures.dart';
import 'test_store.dart';
import '../../../../support/test_app_paths.dart';

/// A [MaterialApp.router] over the real repository (in-memory database) with
/// a host screen at `/`, a list stub at `/playlists` and `/playlists/:uid`
/// built by [pageBuilder]. The list stub is built by [listBuilder]
/// (`router.push('/playlists')` shows it above the host). Use [launch] to run
/// a flow with the host's context.
class PlaylistUiHarness {
  PlaylistUiHarness._(
    this.fixture,
    this.store,
    this.container,
    this.router,
    this._hostKey,
  );

  final PlaylistFixture fixture;
  final TestStore store;
  final ProviderContainer container;
  final GoRouter router;
  final GlobalKey _hostKey;

  static Future<PlaylistUiHarness> pump(
    WidgetTester tester, {
    double width = 400,
    Widget Function(BuildContext, String uid)? pageBuilder,
    Widget Function(BuildContext)? listBuilder,
    bool disableAnimations = false,
    double textScale = 1,
    TextScaler? textScaler,
    Locale locale = const Locale('en'),
    List<Override> overrides = const [],
    SettingsStore? settings,
  }) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = Size(width, 900);
    addTearDown(tester.view.reset);
    final fixture = (await tester.runAsync(PlaylistFixture.open))!;
    final root = Directory.systemTemp.createTempSync('hilody_pl_ui');
    addTearDown(() => root.deleteSync(recursive: true));
    final store = TestStore(fixture.repo);
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(fixture.db),
        playlistStoreProvider.overrideWithValue(store),
        settingsStoreProvider.overrideWithValue(
          settings ?? MemorySettingsStore(),
        ),
        appPathsProvider.overrideWithValue(TestAppPaths.under(root)),
        coverImporterProvider.overrideWithValue(FakeCoverImporter()),
        // Covers are not kept loaded after their tile goes: no 5 s timer.
        customCoverKeepAliveProvider.overrideWithValue(Duration.zero),
        ...overrides,
      ],
    );
    addTearDown(container.dispose);
    final key = GlobalKey();
    late final GoRouter router;
    router = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => Scaffold(body: SizedBox(key: key)),
        ),
        GoRoute(
          path: '/playlists',
          builder: (context, _) => Scaffold(
            body: listBuilder == null
                ? const Text('PLAYLISTS LIST')
                : listBuilder(context),
          ),
        ),
        GoRoute(
          path: '/playlists/:uid',
          // The real detail transition: its exit (`KMotion.pageOut`) is what
          // the delete flow has to wait for.
          pageBuilder: (context, state) => KDetailPage(
            key: state.pageKey,
            child: pageBuilder == null
                ? Scaffold(body: Text('PAGE ${state.pathParameters['uid']}'))
                : pageBuilder(context, state.pathParameters['uid']!),
          ),
        ),
      ],
    );
    addTearDown(router.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp.router(
          theme: buildHilodyTheme(brightness: Brightness.light),
          locale: locale,
          localizationsDelegates: [
            AppLocalizations.delegate,
            ...GlobalMaterialLocalizations.delegates,
          ],
          supportedLocales: AppLocalizations.supportedLocales,
          routerConfig: router,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              disableAnimations: disableAnimations,
              textScaler: textScaler ?? TextScaler.linear(textScale),
            ),
            child: child!,
          ),
        ),
      ),
    );
    await tester.pump();
    return PlaylistUiHarness._(fixture, store, container, router, key);
  }

  BuildContext hostContext(WidgetTester tester) =>
      tester.element(find.byKey(_hostKey, skipOffstage: false));

  AppLocalizations l10n(WidgetTester tester) =>
      AppLocalizations.of(hostContext(tester));

  /// Runs [flow] with the host's context; the future is returned unawaited by
  /// the caller (a dialog future completes when it closes).
  Future<T> launch<T>(
    WidgetTester tester,
    Future<T> Function(BuildContext context) flow,
  ) => flow(hostContext(tester));

  /// Gives playlist [uid] a custom cover row (no files needed).
  Future<void> giveCustomCover(WidgetTester tester, String uid) async {
    await tester.runAsync(
      () => setCustomCover(fixture.db, 'playlist', uid, 'ab/cover-key', now: 1),
    );
  }
}

/// Whether the button found by [finder] can be activated, read from its
/// semantics (a disabled button exposes no tap action).
bool canTap(WidgetTester tester, Finder finder) => tester
    .getSemantics(finder)
    .getSemanticsData()
    .hasAction(SemanticsAction.tap);

/// Playlists (Favorites excluded) as stored now, newest data from the
/// repository.
Future<List<PlaylistSummary>> storedPlaylists(
  WidgetTester tester,
  PlaylistUiHarness h,
) async =>
    (await tester.runAsync(() => h.fixture.repo.watchSummaries().first))!
        .playlists;

/// Toggle state of the control found by [finder], from its semantics.
bool? toggled(WidgetTester tester, Finder finder) {
  final state = tester
      .getSemantics(finder)
      .getSemanticsData()
      .flagsCollection
      .isToggled
      .name;
  return switch (state) {
    'isTrue' => true,
    'isFalse' => false,
    _ => null,
  };
}

/// Creates playlist [name] holding [trackCount] songs and returns its summary.
Future<PlaylistSummary> seedPlaylist(
  WidgetTester tester,
  PlaylistUiHarness h, {
  String name = 'Src',
  String description = '',
  int trackCount = 2,
}) async {
  final uid = (await tester.runAsync(() async {
    // Locators are unique per playlist name, so two seeds do not clash.
    final tracks = [
      for (var i = 0; i < trackCount; i++) await h.fixture.track('$name-$i'),
    ];
    return h.fixture.repo.createPlaylist(
      name: name,
      description: description,
      tracks: tracks,
    );
  }))!;
  return (await storedPlaylists(tester, h)).singleWhere((p) => p.uid == uid);
}

/// Settles animations and lets the timers that cancelled database streams
/// leave behind run, so a test can end with nothing pending.
Future<void> drain(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 1));
  await tester.pump(const Duration(milliseconds: 1));
}

/// [testWidgets] whose body is followed by [drain]: the dialogs watch
/// database streams whose cancellation leaves a timer behind.
void uiTest(String description, Future<void> Function(WidgetTester t) body) =>
    testWidgets(description, (t) async {
      await body(t);
      await drain(t);
    });

/// Waits until [condition] holds while the page runs live: each round lets the
/// real database answer, then moves the fake clock 16 ms so routes, toasts and
/// snack bars proceed. The real-time bound (10 s) is the one that trips under
/// load; [maxFake] is only a backstop far above what 10 s of 16 ms rounds can
/// reach, so a slow machine never fails sooner than the real clock says.
/// Fails naming [what].
Future<void> pumpLiveUntil(
  WidgetTester tester,
  bool Function() condition, {
  String what = 'condition',
}) => pumpUntil(
  tester,
  condition,
  step: const Duration(milliseconds: 16),
  maxFake: const Duration(minutes: 30),
  what: what,
);

/// Waits until the live track ids of playlist [uid] satisfy [ok] and returns
/// them: the result of a write that finishes in real time.
Future<List<int>> eventuallyLive(
  WidgetTester tester,
  PlaylistUiHarness h,
  String uid,
  bool Function(List<int> tracks) ok, {
  String? what,
}) async {
  final end = DateTime.now().add(const Duration(seconds: 10));
  while (true) {
    final tracks = (await tester.runAsync(() => h.fixture.liveTracks(uid)))!;
    if (ok(tracks)) return tracks;
    if (DateTime.now().isAfter(end)) {
      fail('timed out waiting for ${what ?? 'tracks of $uid'}: $tracks');
    }
    await tester.pump(const Duration(milliseconds: 16));
  }
}

/// Taps the Undo action of the toast on screen, after its slide-in finished
/// (a tap during the animation lands off the screen).
Future<void> tapUndo(WidgetTester tester, AppLocalizations l10n) async {
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.text(l10n.libraryMenuUndo));
  await tester.pump();
}
