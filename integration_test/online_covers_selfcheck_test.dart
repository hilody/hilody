import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/library/state/favorites_providers.dart';
import 'package:kanaru/src/library/ui/library_locations.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/state/remote_covers_provider.dart';
import 'package:kanaru/src/online/state/online_cover_providers.dart';
import 'package:kanaru/src/online/state/search/online_search_controller.dart';
import 'package:kanaru/src/online/state/search/online_search_state.dart';
import 'package:kanaru/src/online/ui/rows/online_song_row.dart';
import 'package:kanaru/src/online/ui/search/online_locations.dart';
import 'package:kanaru/src/playback/state/playback_providers.dart';
import 'package:kanaru/src/playback/ui/mini_player.dart';
import 'package:kanaru/src/plugins/data/install/remover.dart' show RemoveResult;
import 'package:kanaru/src/plugins/domain/install/repo_results.dart';
import 'package:kanaru/src/plugins/state/plugin_actions_provider.dart';
import 'package:kanaru/src/plugins/state/plugin_services_provider.dart';
import 'package:kanaru/src/router/state/router_provider.dart';
import 'package:kanaru/src/screens/now_playing/now_playing_path.dart';
import 'package:kanaru/src/screens/now_playing/ui/now_playing_page.dart';
import 'package:kanaru/src/shell/ui/player_bar.dart';
import 'package:flutter/widgets.dart' show Scrollable;
import 'package:material_ui/material_ui.dart' show Brightness;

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
/// - `COVERS_PLUGIN`: `soundcloud` (default) or `jamendo`; both search
///   without user config and allow their artwork hosts in the manifest.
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
    await tester.pumpAndSettle();
    unawaited(router.push(OnlineLocations.input(installId)));
    await tester.pumpAndSettle();
    unawaited(router.push(OnlineLocations.results(installId, query)));
    await app.pumpUntil(
      () {
        final v = c.read(onlineSourceSearchProvider(key));
        if (v is SearchFailed) {
          throw TestFailure('live search failed: ${v.failure.kind.name}');
        }
        return find.byType(OnlineSongRow).evaluate().isNotEmpty;
      },
      what: '$coversPluginName results for "$query"',
      timeout: const Duration(seconds: 60),
    );
    await saveShot(tester, main, Brightness.light, 'covers-1-results');
    selfcheck(
      '1 results: ${find.byType(OnlineSongRow).evaluate().length} rows '
      '(row covers are placeholders in this PR; screenshot covers-1-results)',
    );

    // ---- 2. play the first row, wait for the cache pair ----
    await tester.tap(find.byType(OnlineSongRow).first);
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

    // ---- 3. surfaces: player bar / mini player, Now Playing ----
    // Leave the results page so the bar is the only player surface.
    router.go('/library/songs');
    await tester.pumpAndSettle();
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
      await tester.pumpAndSettle();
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
    await tester.pumpAndSettle();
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
      await tester.pumpAndSettle();
      await saveShot(
        tester,
        desktopShell,
        Brightness.light,
        'covers-3-now-playing',
      );
      selfcheck('3 Now Playing desktop shot taken (queue panel in it)');
    }
    router.go('/library/songs');
    await tester.pumpAndSettle();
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
    await tester.pumpAndSettle();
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
    router.pop();
    await tester.pumpAndSettle();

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
