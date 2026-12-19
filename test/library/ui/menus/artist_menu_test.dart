import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/domain/membership/library_membership.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/domain/browse/browse_items.dart';
import 'package:hilody/src/library/domain/browse/menu_targets.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/library/ui/menus/artist_menu.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody_ui/hilody_ui.dart' show KIcons;

import 'menu_fixtures.dart';

final _key = ArtistKey(groupKey('Vu'));

MenuSpec _menu({
  MenuOrigin origin = const MenuOrigin.list(),
  int own = 2,
  int appears = 1,
  SongKinds? kinds,
}) => buildArtistMenu(
  ArtistMenuData(
    artist: const ArtistSummary(
      key: 'k',
      name: 'Vu',
      trackCount: 10,
      albumCount: 2,
      durationMs: 3600000,
      coverKey: null,
    ),
    key: _key,
    albums: ArtistAlbums(
      own: [for (var i = 0; i < own; i++) albumSummary('Own $i', 'Vu')],
      appears: [
        for (var i = 0; i < appears; i++) albumSummary('Guest $i', 'Other'),
      ],
    ),
    ids: trackIds(10),
    folders: [folderRef('A'), folderRef('B')],
    kinds: kinds ?? (local: 10, remote: 0),
  ),
  origin,
  env(),
);

void main() {
  test('the header has the set-image button', () {
    expect(_menu().header.action?.tooltip, 'Set artist image');
  });

  test('add to playlist takes the artist ids and name', () {
    expect(
      rowOf(_menu(), MenuItemId.playlist).action,
      MenuAction.addToPlaylist(
        AddToPlaylistRequest(tracks: trackIds(10), sourceLabel: 'from Vu'),
      ),
    );
    expect(rowOf(_menu(), MenuItemId.playlist).active, isTrue);
  });

  test('rows and header', () {
    final spec = _menu();
    expect(rowIds(spec.groups), [
      MenuItemId.goArtist,
      MenuItemId.goAlbum,
      MenuItemId.goFolder,
      MenuItemId.play,
      MenuItemId.shuffle,
      MenuItemId.playlist,
      MenuItemId.favorite,
      MenuItemId.ai,
      MenuItemId.advanced,
    ]);
    expect(rowIds(spec.advanced), [
      MenuItemId.split,
      MenuItemId.hide,
      MenuItemId.delete,
    ]);
    expect(spec.header.subtitle, '2 albums · 10 songs · 1 h');
    expect(rowOf(spec, MenuItemId.split).soon, isTrue);
  });

  test('3 albums: chips, own first, then the ones the artist appears on', () {
    final row = rowOf(_menu(), MenuItemId.goAlbum);
    expect(row.chips.map((c) => c.label), ['Own 0', 'Own 1', 'Guest 0']);
    expect(row.chipsOpen, isTrue);
    expect(row.subtitle, '2 albums · appears on 1');
  });

  test('4 or more albums: a page with two headed groups', () {
    final spec = _menu(own: 2, appears: 2);
    expect(rowOf(spec, MenuItemId.goAlbum).page, 'albums');
    final page = spec.pages['albums']!;
    expect(page.title, 'Albums · Vu');
    expect(page.groupTitles, ['Albums', 'Appears on']);
    expect(page.groups.map((g) => g.length), [2, 2]);
    // Each row shows its album's cover.
    expect(page.groups.expand((g) => g).every((i) => i.cover != null), isTrue);
  });

  test('no albums: dimmed row', () {
    final row = rowOf(_menu(own: 0, appears: 0), MenuItemId.goAlbum);
    expect(row.enabled, isFalse);
    expect(row.subtitle, 'No album');
  });

  test(
    'own page hides the artist link and play, and links to no self page',
    () {
      final spec = _menu(origin: const MenuOrigin.own());
      expect(hasRow(spec, MenuItemId.goArtist), isFalse);
      expect(hasRow(spec, MenuItemId.play), isFalse);
      expect(hasRow(spec, MenuItemId.shuffle), isFalse);
      expect(goLocations(spec), isNot(contains(LibraryLocations.artist(_key))));
    },
  );

  test('several folders open a page', () {
    expect(_menu().pages['folders']!.groups.single, hasLength(2));
  });

  test(
    'Advanced rows adapt for local-only, mixed, and online-only artists',
    () {
      final local = _menu();
      expect(rowOf(local, MenuItemId.hide).soon, isFalse);
      expect(rowOf(local, MenuItemId.hide).active, isTrue);
      expect(rowOf(local, MenuItemId.hide).action, isA<RunAction>());

      final mixed = _menu(kinds: (local: 8, remote: 2));
      expect(rowIds(mixed.advanced), [
        MenuItemId.split,
        MenuItemId.hide,
        MenuItemId.delete,
      ]);
      expect(rowOf(mixed, MenuItemId.hide).active, isTrue);
      expect(
        rowOf(mixed, MenuItemId.hide).subtitle,
        '8 local songs: keep files · 2 online songs: remove',
      );
      expect(rowOf(mixed, MenuItemId.delete).subtitle, '8 files');

      final onlineOnly = _menu(kinds: (local: 0, remote: 4));
      expect(rowIds(onlineOnly.advanced), [
        MenuItemId.split,
        MenuItemId.library,
      ]);
      final remove = rowOf(onlineOnly, MenuItemId.library);
      expect(remove.title, 'Remove from library');
      expect(remove.subtitle, '4 online songs');
      expect(remove.icon, KIcons.removeFromLibrary);
      expect(remove.active, isTrue);
      expect(hasRow(onlineOnly, MenuItemId.delete), isFalse);
    },
  );
}
