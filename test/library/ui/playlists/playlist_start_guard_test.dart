import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_ids.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_models.dart';
import 'package:kanaru/src/library/ui/playlists/list/playlist_tile.dart';
import 'package:kanaru/src/library/ui/playlists/page/playlist_hero.dart';
import 'package:kanaru/src/library/ui/playlists/playlist_page.dart';
import 'package:kanaru/src/platform/state/file_manager_provider.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import '../../../support/real_player_blocked_support.dart';
import 'support/playlist_menu_support.dart';
import 'support/playlist_page_support.dart' show settlePlaylistPage;
import 'support/playlist_ui_harness.dart';

/// Playlists made only of songs of a removed plugin, over the real player
/// that is already playing files: pressing play must leave that queue alone.
class _Rig {
  _Rig(this.h, this.world, this.running);

  final PlaylistUiHarness h;
  final BlockedWorld world;
  final RunningQueue running;

  /// A playlist of the online songs; its summary as the list shows it.
  Future<PlaylistSummary> playlist(WidgetTester t) async {
    final uid = (await t.runAsync(
      () => h.fixture.repo.createPlaylist(name: 'Road', tracks: world.online),
    ))!;
    return (await storedPlaylists(t, h)).singleWhere((p) => p.uid == uid);
  }
}

Future<_Rig> _pump(
  WidgetTester t, {
  Widget Function(BuildContext, String uid)? pageBuilder,
  Widget Function(BuildContext)? listBuilder,
}) async {
  final h = await PlaylistUiHarness.pump(
    t,
    pageBuilder: pageBuilder,
    listBuilder: listBuilder,
    overrides: [
      fileManagerProvider.overrideWithValue(NoFileManager()),
      ...removedPluginOverrides(),
    ],
  );
  final world = (await t.runAsync(() => BlockedWorld.seed(h.fixture.db)))!;
  final running = await RunningQueue.start(t, h.container, world.files);
  return _Rig(h, world, running);
}

/// A test whose tree and container go before the final drain, so the
/// throttled queries and the player leave no timer behind.
void _rigTest(String description, Future<_Rig> Function(WidgetTester t) body) =>
    testWidgets(description, (t) async {
      final rig = await body(t);
      await t.pumpWidget(const SizedBox());
      rig.h.container.dispose();
      await drain(t);
    });

Widget _page(BuildContext _, String uid) =>
    Scaffold(body: PlaylistPage(uid: uid));

Future<void> _open(WidgetTester t, _Rig rig, String path) async {
  unawaited(rig.h.router.push<void>(path));
  await settlePlaylistPage(t);
}

Finder _heroPlay() => find.descendant(
  of: find.byType(PlaylistHero),
  matching: find.byType(FilledButton),
);

void main() {
  setUpAll(() => initializeDateFormatting('en'));

  _rigTest('the ▶ of a playlist page keeps the running queue', (t) async {
    final rig = await _pump(t, pageBuilder: _page);
    final summary = await rig.playlist(t);
    await _open(t, rig, '/playlists/${summary.uid}');
    await t.tap(_heroPlay());
    await rig.running.settle(t);
    rig.running.expectKept();
    return rig;
  });

  _rigTest('the ▶ of the Yêu thích page keeps the running queue', (t) async {
    final rig = await _pump(t, pageBuilder: _page);
    await t.runAsync(
      () => rig.h.store.addToPlaylists(
        tracks: rig.world.online,
        playlistUids: [PlaylistUids.favorites],
      ),
    );
    await _open(t, rig, '/playlists/${PlaylistUids.favorites}');
    await t.tap(_heroPlay());
    await rig.running.settle(t);
    rig.running.expectKept();
    return rig;
  });

  _rigTest('the ▶ of a playlist row keeps the running queue', (t) async {
    late PlaylistSummary summary;
    final rig = await _pump(
      t,
      listBuilder: (_) => PlaylistTile(playlist: summary),
    );
    summary = await rig.playlist(t);
    await _open(t, rig, '/playlists');
    await t.tap(byIconButton(rig.h.l10n(t).plScreensPlay));
    await rig.running.settle(t);
    rig.running.expectKept();
    return rig;
  });

  _rigTest('"Play" in the menu of a playlist keeps the running queue', (
    t,
  ) async {
    late PlaylistSummary summary;
    final rig = await _pump(
      t,
      listBuilder: (_) => PlaylistTile(playlist: summary),
    );
    summary = await rig.playlist(t);
    await _open(t, rig, '/playlists');
    final l10n = rig.h.l10n(t);
    await t.tap(byIconButton(l10n.libraryMenuMore));
    await settlePlaylistPage(t);
    await t.tap(find.text(l10n.libraryPlay));
    await rig.running.settle(t);
    rig.running.expectKept();
    return rig;
  });
}
