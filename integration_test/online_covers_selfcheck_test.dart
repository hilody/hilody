import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/foundation/format/duration_clock.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_ids.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_models.dart'
    show PlaylistSummary;
import 'package:kanaru/src/library/state/favorites_providers.dart';
import 'package:kanaru/src/library/state/playlists/playlist_providers.dart';
import 'package:kanaru/src/library/ui/browse/library_labels.dart'
    show formatTotalDuration;
import 'package:kanaru/src/library/ui/menus/more_button.dart';
import 'package:kanaru/src/library/ui/playlists/page/playlist_hero.dart';
import 'package:kanaru/src/library/ui/songs/song_tile.dart';
import 'package:kanaru/src/library/ui/library_locations.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/state/remote_covers_provider.dart';
import 'package:kanaru/src/online/state/online_cover_providers.dart';
import 'package:kanaru/src/online/state/search/online_search_controller.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/ui/rows/online_card_row.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';
import 'package:kanaru/src/playback/state/now_playing_panel.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/state/track_info_providers.dart';
import 'package:kanaru/src/playback/ui/mini_player.dart';
import 'package:kanaru/src/plugins/data/install/remover.dart' show RemoveResult;
import 'package:kanaru/src/plugins/domain/install/repo_results.dart';
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_services_provider.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru/src/screens/now_playing/now_playing_path.dart';
import 'package:kanaru/src/screens/now_playing/ui/now_playing_page.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/desktop_now_playing.dart';
import 'package:kanaru/src/screens/now_playing/ui/mobile/now_playing_header.dart';
import 'package:kanaru/src/screens/now_playing/ui/desktop/desktop_now_playing_header.dart';
import 'package:kanaru/src/shell/ui/desktop_now_playing_overlay.dart';
import 'package:kanaru/src/shell/ui/desktop_shell.dart';
import 'package:kanaru/src/shell/ui/mobile_shell.dart';
import 'package:kanaru/src/shell/ui/player_bar.dart';
import 'package:flutter/widgets.dart' show Scrollable;
import 'package:kanaru_ui/kanaru_ui.dart' show KEqualizerIcon, KPlayMark;
import 'package:material_ui/material_ui.dart' show Brightness;

import '../test/support/icon_button_finders.dart';
import 'support/harness.dart';
import 'support/online_covers_probe.dart';
import 'support/online_search_shots.dart';

/// Device self-check of plugin covers (live): install the plugin (SoundCloud, or
/// `COVERS_PLUGIN=jamendo`) from the served
/// plugins clone, search "Shape of You", play the first row, then prove the
/// Rust importer wrote the `<itemKey>.<coverKey>.{thumb,full}.jpg` pair under
/// `online-covers/<group>/`, that the mini player / player bar, Now Playing
/// and the Favourites row draw it, what the media session holds, and that
/// removing the plugin deletes the folder and brings the placeholder back.
///
/// Environment (or `--dart-define=NAME=value`):
/// - `LIVE=1`: required; without it the test is skipped. Needs the plugins
///   clone served at `http://localhost:8765/plugins.json` (on the phone also
///   `adb reverse tcp:8765 tcp:8765`) and network.
/// - `COVERS_PLUGIN`: `soundcloud` (default), `jamendo` or `youtube`; all
///   search without user config and allow their artwork hosts in the manifest
///   (`i.ytimg.com` for YouTube). Use `youtube` to exercise the duration
///   fallback: its cards may carry no duration.
/// - `SHOT_DIR`: folder that gets `{mobile,desktop}/covers-*-light.png`.
///   Without it every PNG is printed as `KSHOT` lines.
///
/// Every step prints a `SELFCHECK:` line. Screenshots never fail the run;
/// they are compared with the mockups by eye. Rows of search results still
/// show placeholders in the first cover PR: the results shot records that.
///
/// What changes on the device: the plugin is installed, played and
/// removed again; the played song stays in the library as a favourite row
/// (its plugin is gone, the row stays); the served repository is removed
/// again when this run added it.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'online covers: import, surfaces, media session, favourites, purge',
    (tester) async {
      await _run(tester);
    },
    skip: !liveEnabled,
    timeout: const Timeout(Duration(minutes: 6)),
  );
}

Future<void> _run(WidgetTester tester) async {
  // A tap that misses its target fails at once instead of timing out later.
  WidgetController.hitTestWarningShouldBeFatal = true;
  addTearDown(() => WidgetController.hitTestWarningShouldBeFatal = false);
  // The phone keeps its own window; Linux gets a desktop window first and a
  // mobile one for the player and Now Playing shots.
  final main = Platform.isLinux ? desktopShell : mobileShell;
  if (Platform.isLinux) {
    await fitWindow(tester, desktopShell);
    addTearDown(tester.view.reset);
  }
  final app = await startKanaru(tester);
  final c = app.container;
  final router = c.read(routerProvider);
  final repo = await installCoversPlugin(c);
  final installId = repo.installId;
  selfcheck('1 plugin installed: $coversPluginName install=$installId');
  var ok = false;
  try {
    // ---- 1. search, results page (placeholders expected in this PR) ----
    const query = 'Shape of You';
    final key = (installId: installId, query: query);
    router.go('/online');
    await pumpFor(tester);
    unawaited(router.push(OnlineLocations.input(installId)));
    await pumpFor(tester);
    unawaited(router.push(OnlineLocations.results(installId, query)));
    await app.pumpUntil(
      () {
        final v = c.read(onlineSourceSearchProvider(key));
        if (v is SearchFailed) {
          throw TestFailure('live search failed: ${v.failure.kind.name}');
        }
        return find.byType(OnlineCardRow).evaluate().isNotEmpty;
      },
      what: '$coversPluginName results for "$query"',
      timeout: const Duration(seconds: 60),
    );
    await saveShot(tester, main, Brightness.light, 'covers-1-results');
    selfcheck(
      '1 results: ${find.byType(OnlineCardRow).evaluate().length} rows '
      '(row covers are placeholders in this PR; screenshot covers-1-results)',
    );

    // ---- 2. play the first row, wait for the cache pair ----
    await tester.tap(find.byType(OnlineCardRow).first);
    await app.pumpUntil(
      () => c.read(nowPlayingProvider).value?.playing ?? false,
      what: 'playback of the first row',
      timeout: const Duration(seconds: 60),
    );
    final trackId = c.read(nowPlayingProvider).value!.trackId!;
    final db = c.read(appDatabaseProvider);
    final row = await (db.select(
      db.tracks,
    )..where((t) => t.id.equals(trackId.value))).getSingle();
    final locator = row.locator;
    final durationAtPlay = row.durationMs;
    expect(
      row.coverUrl,
      isNotNull,
      reason: 'the plugin gave no cover link the manifest hosts allow',
    );
    selfcheck('2 cover link host: ${Uri.tryParse(row.coverUrl!)?.host}');
    final itemKey = remoteCoverItemKey(
      RemoteCoverRef(
        installId: installId,
        kind: RemoteCoverKind.track,
        itemId: locator,
      ),
    );
    final covers = c.read(remoteCoversProvider);
    // groupOf is a snapshot of the install watcher: wait for it to know us.
    await app.pumpUntil(
      () => covers.groupOf(installId).isNotEmpty,
      what: 'the cover cache to know the install',
      timeout: const Duration(seconds: 10),
    );
    final group = covers.groupOf(installId);
    final root = c.read(onlineCoversRootProvider);
    final groupDir = Directory('${root.path}/$group');
    selfcheck('2 playing; waiting for the pair in ${groupDir.path}');
    await app.pumpUntil(
      () => coverPair(groupDir, itemKey) != null,
      what: 'a .thumb.jpg + .full.jpg pair for the playing song in $groupDir',
      timeout: const Duration(seconds: 20),
    );
    final pair = coverPair(groupDir, itemKey)!;
    expect(hasJpegMagic(pair.thumb), isTrue, reason: 'thumb is a JPEG');
    expect(hasJpegMagic(pair.full), isTrue, reason: 'full is a JPEG');
    final thumb = await imageSize(tester, pair.thumb);
    final full = await imageSize(tester, pair.full);
    expect(thumb.width, lessThanOrEqualTo(256), reason: 'thumb width');
    expect(full.width, lessThanOrEqualTo(1024), reason: 'full width');
    selfcheck(
      '2 pair ok: thumb ${thumb.width}x${thumb.height} '
      '${pair.thumb.lengthSync()} B, full ${full.width}x${full.height} '
      '${pair.full.lengthSync()} B',
    );

    // ---- 2b. duration: the card's, or the engine's written by the fallback ----
    int? storedMs;
    final durationDeadline = DateTime.now().add(const Duration(seconds: 15));
    while (DateTime.now().isBefore(durationDeadline)) {
      final r = await (db.select(
        db.tracks,
      )..where((t) => t.id.equals(trackId.value))).getSingle();
      if ((r.durationMs ?? 0) > 0) {
        storedMs = r.durationMs;
        break;
      }
      await tester.pump(const Duration(milliseconds: 500));
      await Future<void>.delayed(const Duration(milliseconds: 500));
    }
    expect(
      storedMs,
      isNotNull,
      reason: 'tracks.duration_ms still null/0 15 s after playback loaded',
    );
    final info = await c.read(trackInfoProvider(trackId).future);
    expect(info?.durationMs, storedMs, reason: 'TrackInfo.durationMs');
    selfcheck(
      '2b duration $storedMs ms; at play start the row had '
      '${durationAtPlay ?? 'NULL'} -> '
      '${(durationAtPlay ?? 0) > 0 ? 'CARD duration (or already filled)' : 'FALLBACK wrote the engine duration'}',
    );

    // Audio keeps animations running (seek bar, equalizer, marquee); the
    // rest of the run looks at a paused player.
    await pausePlayback(app);
    selfcheck('2c playback paused for the surface checks');

    // ---- 3. surfaces: player bar / mini player, Now Playing ----
    // Leave the results page so the bar is the only player surface.
    router.go('/library/songs');
    await pumpFor(tester);
    final barScope = Platform.isLinux
        ? find.byType(PlayerBar)
        : find.byType(MiniPlayer);
    await app.pumpUntil(
      () => remoteCoversShown() >= 1,
      what: 'a plugin cover drawn (not the placeholder) in the player bar',
      timeout: const Duration(seconds: 15),
    );
    await saveShot(tester, main, Brightness.light, 'covers-3-player-bar');
    selfcheck(
      '3 player bar: ${remoteCoversShown(scope: barScope)} / '
      '${remoteCoversTotal(scope: barScope)} remote covers drawn in '
      '${Platform.isLinux ? 'PlayerBar' : 'MiniPlayer'}; '
      '${remoteCoversShown()} drawn in the whole tree',
    );

    if (Platform.isLinux) {
      await fitWindow(tester, mobileShell);
      await pumpFor(tester);
      await app.pumpUntil(
        () => remoteCoversShown(scope: find.byType(MiniPlayer)) >= 1,
        what: 'the mini player drawing the plugin cover (mobile window)',
        timeout: const Duration(seconds: 15),
      );
      await saveShot(tester, mobileShell, Brightness.light, 'covers-3-mini');
      selfcheck('3 mini player (412x915): cover drawn');
    }
    final shell = Platform.isLinux ? mobileShell : main;
    unawaited(router.push(nowPlayingPath));
    await pumpFor(tester);
    final nowPlaying = find.byType(NowPlayingPage);
    await app.pumpUntil(
      () => remoteCoversShown(scope: nowPlaying) >= 1,
      what: 'Now Playing drawing the plugin cover',
      timeout: const Duration(seconds: 15),
    );
    await saveShot(tester, shell, Brightness.light, 'covers-3-now-playing');
    selfcheck(
      '3 Now Playing: ${remoteCoversShown(scope: nowPlaying)} / '
      '${remoteCoversTotal(scope: nowPlaying)} remote covers drawn '
      '(queue strip / panel included)',
    );
    if (Platform.isLinux) {
      await fitWindow(tester, desktopShell);
      await pumpFor(tester);
      await saveShot(
        tester,
        desktopShell,
        Brightness.light,
        'covers-3-now-playing',
      );
      selfcheck('3 Now Playing desktop shot taken (queue panel in it)');
    }
    router.go('/library/songs');
    await pumpFor(tester);
    selfcheck('3 queue sheet/menu not opened by this test: check by hand');

    // ---- 4. media session art ----
    final root4 = root.path;
    final art = await _waitMprisArt(app, tester);
    if (art == null) {
      selfcheck(
        '4 media session: not readable from the app. Linux: run '
        '`playerctl metadata mpris:artUrl` (or busctl --user) now (expect file://$root4/...); '
        'Android: `adb shell dumpsys media_session | grep -i -A3 metadata`',
      );
    } else {
      selfcheck('4 MPRIS artUrl = $art');
      expect(art, startsWith('file://'), reason: 'art is a local file');
      expect(
        Uri.parse(art).toFilePath(),
        startsWith(root4),
        reason: 'art lives under the online-covers root',
      );
    }

    // ---- 5. favourite the song, open Yêu thích ----
    await c.read(favoritesControllerProvider).setFavorite([trackId], true);
    unawaited(router.push(LibraryLocations.playlist('favorites')));
    await pumpFor(tester);
    final lists = find.byType(Scrollable);
    await app.pumpUntil(
      () => remoteCoversShown(scope: lists) >= 1,
      what: 'the favourites row drawing the plugin cover',
      timeout: const Duration(seconds: 15),
    );
    await saveShot(tester, main, Brightness.light, 'covers-5-favourites');
    selfcheck(
      '5 favourites: ${remoteCoversShown(scope: lists)} / '
      '${remoteCoversTotal(scope: lists)} row covers drawn',
    );

    // 5a. duration on the row and in the header total
    final l10n = appL10n(tester);
    final clock = formatClock(Duration(milliseconds: storedMs!));
    final rowTime = find.descendant(
      of: find.byType(SongTile),
      matching: find.text(clock),
    );
    await app.pumpUntil(
      () => rowTime.evaluate().isNotEmpty,
      what: 'the favourites row showing its time "$clock"',
      timeout: const Duration(seconds: 15),
    );
    final total = heroTotalText(find.byType(PlaylistHero));
    expect(total, isNotNull, reason: 'favourites header has no total line');
    expect(
      total,
      isNot(formatTotalDuration(l10n, 0)),
      reason: 'favourites header total is zero',
    );
    await saveShot(tester, main, Brightness.light, 'covers-5-duration');
    selfcheck('5a row time "$clock" shown; header total "$total"');

    // 5b. row mark vs mini player / player bar (logged, not asserted: the
    // pause glyph is a pending design decision)
    final barNow = Platform.isLinux
        ? find.byType(PlayerBar)
        : find.byType(MiniPlayer);
    String marks(String when) {
      final eq = find
          .descendant(
            of: find.byType(SongTile),
            matching: find.byType(KEqualizerIcon),
          )
          .evaluate()
          .map((e) => (e.widget as KEqualizerIcon).mark == KPlayMark.playing)
          .toList();
      final pauseBtn = find
          .descendant(of: barNow, matching: byAnyIconButton(l10n.playbackPause))
          .evaluate()
          .length;
      final playBtn = find
          .descendant(of: barNow, matching: byAnyIconButton(l10n.playbackPlay))
          .evaluate()
          .length;
      return '5b $when: engine playing=${c.read(isPlayingProvider)}; row '
          'equalizer.playing=$eq; bar shows pause-button=$pauseBtn '
          'play-button=$playBtn';
    }

    await c.read(playerControllerProvider).play();
    await app.pumpUntil(
      () => c.read(isPlayingProvider),
      what: 'the player to resume',
      timeout: const Duration(seconds: 10),
    );
    await pumpFor(tester, const Duration(milliseconds: 400));
    selfcheck(marks('playing'));
    await pausePlayback(app);
    await pumpFor(tester, const Duration(milliseconds: 400));
    selfcheck(marks('paused'));
    await saveShot(tester, main, Brightness.light, 'covers-5-paused');

    // Steps 5c to 5e run on the desktop shell: put the window back at its
    // size explicitly (step 3 left it mobile-sized on a failed path).
    if (Platform.isLinux) await fitWindow(tester, desktopShell);
    selfcheck(
      '5c window ${tester.view.physicalSize.width.round()}x'
      '${tester.view.physicalSize.height.round()} '
      'DesktopShell=${find.byType(DesktopShell).evaluate().length} '
      'MobileShell=${find.byType(MobileShell).evaluate().length}',
    );

    // 5c. ⋮ of the favourites row
    final rowMenu = await openMenuExpectNoGoneNotice(
      app,
      tester,
      find.descendant(
        of: find.byType(SongTile),
        matching: find.byType(LibraryMoreButton),
      ),
      what: 'favourites row',
    );
    selfcheck(
      '5c favourites row menu opened, rows seen: $rowMenu; no gone notice',
    );
    router.pop();
    await pumpFor(tester);

    // 5d. ⋮ of Now Playing. Desktop shows it as an overlay panel opened
    // through the panel provider; the mobile page is the /now-playing route.
    final npPanel = c.read(nowPlayingPanelProvider.notifier);
    // Decide by the shell that is showing, not by the platform.
    final desktopShowing = find.byType(DesktopShell).evaluate().isNotEmpty;
    if (desktopShowing) {
      npPanel.open();
    } else {
      unawaited(router.push(nowPlayingPath));
    }
    // KIconButton keeps its tooltip out of semantics: find.byTooltip never
    // matches it. Scope to the header: the queue panel has "More" buttons too.
    final moreButton = find.descendant(
      of: desktopShowing
          ? find.byType(DesktopNowPlayingHeader)
          : find.byType(NowPlayingHeader),
      matching: byIconButton(l10n.playbackMore),
    );
    try {
      await app.pumpUntil(
        () => moreButton.evaluate().isNotEmpty,
        what: 'the Now Playing ⋮ button',
        timeout: const Duration(seconds: 10),
      );
      // Desktop: the screen exists from the first frame of its slide-in, a
      // full height below the window; tap only once it has covered the region.
      if (desktopShowing) {
        await app.pumpUntil(
          () => c.read(nowPlayingPanelProvider).covered,
          what: 'Now Playing to finish sliding in',
          timeout: const Duration(seconds: 10),
        );
      }
    } on TestFailure {
      selfcheck(
        '5d NP ⋮ missing: desktopShowing=$desktopShowing window='
        '${tester.view.physicalSize} header='
        '${find.byType(DesktopNowPlayingHeader).evaluate().length} '
        'DesktopNowPlaying=${find.byType(DesktopNowPlaying).evaluate().length} '
        'location=${router.state.uri} panelOpen='
        '${c.read(nowPlayingPanelProvider).open} '
        'NowPlayingPage=${find.byType(NowPlayingPage).evaluate().length} '
        'DesktopNowPlayingOverlay='
        '${find.byType(DesktopNowPlayingOverlay).evaluate().length}',
      );
      rethrow;
    }
    final npMenu = await openMenuExpectNoGoneNotice(
      app,
      tester,
      moreButton,
      what: 'Now Playing',
    );
    selfcheck('5d Now Playing menu opened, rows seen: $npMenu; no gone notice');
    if (desktopShowing) {
      npPanel.close();
    } else {
      router.pop();
    }
    await pumpFor(tester);

    // 5e. Yêu thích is not in the Playlists list (sidebar on desktop, hub
    // tile on mobile); its cover is drawn by the hero of its own page.
    // Nothing watches the summary here, so it would not load unless this
    // test listens to it.
    final favSub = c.listen(favoritesSummaryProvider, (_, _) {});
    final PlaylistSummary? favSummary;
    try {
      await app.pumpUntil(
        () => favSub.read().value != null,
        what: 'the Favorites summary to load',
        timeout: const Duration(seconds: 10),
      );
      favSummary = favSub.read().value;
    } finally {
      favSub.close();
    }
    expect(
      favSummary?.autoCovers.where((a) => a.remote != null),
      isNotEmpty,
      reason: 'Favorites summary carries no remote cover origin',
    );
    router.go(LibraryLocations.playlist(PlaylistUids.favorites));
    await pumpFor(tester);
    final favHero = find.byType(PlaylistHero);
    await app.pumpUntil(
      () => remoteCoversShown(scope: favHero) >= 1,
      what: 'the Favorites hero drawing the remote cover (not the placeholder)',
      timeout: const Duration(seconds: 15),
    );
    await saveShot(tester, main, Brightness.light, 'covers-5-favourites-hero');
    selfcheck(
      '5e favourites hero: ${remoteCoversShown(scope: favHero)} / '
      '${remoteCoversTotal(scope: favHero)} remote covers drawn',
    );

    await pausePlayback(app);
    // ---- 6. remove the plugin: folder gone, placeholder back ----
    final removed = await c
        .read(pluginActionsProvider)
        .remover
        .remove(installId);
    expect(removed, RemoveResult.removed);
    selfcheck('6 plugin removed');
    await app.pumpUntil(
      () => !groupDir.existsSync(),
      what: 'the cover folder $groupDir to be deleted',
      timeout: const Duration(seconds: 5),
    );
    selfcheck('6 group folder gone');
    await app.pumpUntil(
      () => remoteCoversShown() == 0,
      what: 'the placeholder back on every plugin-song cover',
      timeout: const Duration(seconds: 5),
    );
    await saveShot(tester, main, Brightness.light, 'covers-6-after-remove');
    selfcheck(
      '6 placeholder back: ${remoteCoversTotal()} remote covers on screen, '
      '0 drawing an image',
    );
    ok = true;
  } finally {
    // The test-only repository goes again; plugins from it stay (none here).
    try {
      final result = await c
          .read(pluginServicesProvider)
          .repos
          .remove(repo.repoId);
      if (repo.addedRepo && result == RepoRemoveResult.failed) {
        final msg = 'the test repository could not be removed';
        if (ok) throw TestFailure(msg);
        selfcheck(msg);
      }
    } on TestFailure {
      rethrow;
    } on Object catch (e) {
      if (ok) throw TestFailure('removing the test repository failed: $e');
      selfcheck('removing the test repository failed: $e');
    }
    // A leftover install of the plugin (a failed run) is removed as well.
    try {
      await c.read(pluginActionsProvider).remover.remove(installId);
    } on Object catch (e) {
      selfcheck('cleanup remove of the plugin: $e');
    }
  }
  selfcheck('DONE');
}

/// Polls MPRIS for up to 15 s (the art is published after the cover
/// arrives). Null when it cannot be read from here.
Future<String?> _waitMprisArt(RunningApp app, WidgetTester tester) async {
  final deadline = DateTime.now().add(const Duration(seconds: 15));
  while (DateTime.now().isBefore(deadline)) {
    final art = await mprisArtUrl(tester);
    if (art != null) return art;
    if (!Platform.isLinux) return null;
    await tester.pump(const Duration(seconds: 1));
    await Future<void>.delayed(const Duration(milliseconds: 500));
  }
  return null;
}
