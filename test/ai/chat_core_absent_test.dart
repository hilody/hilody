import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/browse/browse_items.dart';
import 'package:hilody/src/library/domain/browse/menu_targets.dart';
import 'package:hilody/src/library/ui/menus/album_menu.dart';
import 'package:hilody/src/library/ui/menus/artist_menu.dart';
import 'package:hilody/src/library/ui/menus/ask_ai_entry.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/selection_menu.dart';
import 'package:hilody/src/library/ui/menus/song_menu.dart';
import 'package:hilody/src/library/ui/playlists/menu/playlist_menu_spec.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:intl/date_symbol_data_local.dart';

import '../library/playlists/support/playlist_fixtures.dart';
import '../library/ui/menus/menu_fixtures.dart';
import '../support/app_harness.dart';
import 'support/chat_core_absent.dart';

void main() {
  for (final MapEntry(key: shell, value: width) in shellWidths.entries) {
    testWidgets('$shell: the app has no "Ask AI" entry', (tester) async {
      final container = await pumpHilodyApp(
        tester,
        width: width,
        overrides: withoutChatEngine(),
      );
      expect(container.read(askAiEntryProvider), isNull);
    });
  }

  test('no menu has an "Ask AI" row', () async {
    await initializeDateFormatting('en');
    final fixture = await PlaylistFixture.open();
    final uid = await fixture.repo.createPlaylist(
      name: 'Chill',
      tracks: await fixture.tracks(2),
    );
    final playlist = (await fixture.repo.loadPlaylist(uid))!;
    final container = ProviderContainer(overrides: withoutChatEngine());
    addTearDown(container.dispose);
    final menuEnv = MenuEnv(
      l10n: l10n,
      canReveal: true,
      pathOf: (_) => null,
      askAi: container.read(askAiEntryProvider),
    );
    final artist = ArtistKey(groupKey('Vu'));

    final song = buildSongMenu(
      SongMenuData(
        info: trackInfo(id: 7, title: 'So What'),
        links: trackLinks(),
        favorite: false,
        selected: false,
      ),
      const MenuOrigin.list(),
      menuEnv,
    );
    final album = buildAlbumMenu(
      AlbumMenuData(
        album: albumSummary('Blue', 'Miles'),
        key: albumKeyOf('Blue', 'Miles'),
        ids: trackIds(3),
        folders: [folderRef('Blue')],
      ),
      const MenuOrigin.list(),
      menuEnv,
    );
    final artistMenu = buildArtistMenu(
      ArtistMenuData(
        artist: ArtistSummary(
          key: artist.encode(),
          name: 'Vu',
          trackCount: 10,
          albumCount: 1,
          durationMs: 3600000,
          coverKey: null,
        ),
        key: artist,
        albums: ArtistAlbums(
          own: [albumSummary('Own', 'Vu')],
          appears: const [],
        ),
        ids: trackIds(10),
        folders: [folderRef('A')],
      ),
      const MenuOrigin.list(),
      menuEnv,
    );
    final selection = buildSelectionMenu(
      SelectionMenuData(
        ids: trackIds(2),
        durationMs: 360000,
        allFavorite: false,
      ),
      menuEnv,
    );
    final playlistMenu = buildPlaylistMenu(
      playlist,
      menuEnv,
      onOwnPage: false,
      desktop: false,
    );

    for (final (name, spec) in [
      ('song', song),
      ('album', album),
      ('artist', artistMenu),
      ('selection', selection),
    ]) {
      expect(hasRow(spec, MenuItemId.ai), isFalse, reason: name);
    }
    expect(hasRow(playlistMenu, MenuItemId.playlistAskAi), isFalse);
  });
}
