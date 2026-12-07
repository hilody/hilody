import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart' show AsyncData;
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_ids.dart';
import 'package:kanaru/src/library/ui/playlists/playlist_page.dart';
import 'package:kanaru/src/media/domain/cover_colors.dart';
import 'package:kanaru/src/media/domain/remote_covers.dart';
import 'package:kanaru/src/media/state/remote_cover_colors_provider.dart';
import 'package:kanaru/src/platform/state/file_manager_provider.dart';
import 'package:material_ui/material_ui.dart';

import 'package:kanaru/src/plugins/state/remote_sources_provider.dart';

import '../../../support/blocked_source_support.dart';
import '../../../support/real_player_blocked_support.dart';
import 'support/playlist_menu_support.dart';
import 'support/playlist_page_support.dart' show settlePlaylistPage;
import 'support/playlist_ui_harness.dart';

/// Playlist pages whose first picture is the cover of an online song: the
/// page tint reads that cover's colours.
void main() {
  setUpAll(() => initializeDateFormatting('en'));

  Future<List<({RemoteCoverRef ref, bool urgent})>> open(
    WidgetTester t, {
    required bool favorites,
  }) async {
    final requests = <({RemoteCoverRef ref, bool urgent})>[];
    final h = await PlaylistUiHarness.pump(
      t,
      pageBuilder: (_, uid) => Scaffold(body: PlaylistPage(uid: uid)),
      overrides: [
        fileManagerProvider.overrideWithValue(NoFileManager()),
        remoteSourcesProvider.overrideWithValue(availableSources()),
        remoteCoverColorsProvider.overrideWith((ref, request) {
          requests.add(request);
          return const AsyncData<CoverColors?>(
            CoverColors(seed: 0xFF22AA44, palette: [0xFF22AA44]),
          );
        }),
      ],
    );
    final uid = (await t.runAsync(() async {
      final world = await BlockedWorld.seed(h.fixture.db, onlineCount: 2);
      await h.fixture.db.customStatement(
        "UPDATE tracks SET cover_url = 'https://cdn.example/a.jpg' "
        "WHERE status = 'remote'",
      );
      if (favorites) {
        await h.store.addToPlaylists(
          tracks: world.online,
          playlistUids: [PlaylistUids.favorites],
        );
        return PlaylistUids.favorites;
      }
      return h.fixture.repo.createPlaylist(name: 'Road', tracks: world.online);
    }))!;
    unawaited(h.router.push<void>('/playlists/$uid'));
    await settlePlaylistPage(t);
    await t.pumpWidget(const SizedBox());
    return requests;
  }

  testWidgets('a playlist asks for the colours of a plugin cover', (t) async {
    final requests = await open(t, favorites: false);
    expect(requests.where((r) => r.urgent), isNotEmpty);
  });

  testWidgets('Yêu thích asks for the colours of a plugin cover', (t) async {
    final requests = await open(t, favorites: true);
    expect(requests.where((r) => r.urgent), isNotEmpty);
  });
}
