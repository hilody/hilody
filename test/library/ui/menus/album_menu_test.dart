import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/library/domain/playlists/playlist_models.dart';
import 'package:kanaru/src/library/ui/library_locations.dart';
import 'package:kanaru/src/library/ui/menus/album_menu.dart';
import 'package:kanaru/src/library/ui/menus/menu_model.dart';
import 'package:kanaru/src/library/ui/menus/menu_origin.dart';
import 'package:kanaru/src/media/domain/play_context.dart';

import 'menu_fixtures.dart';

MenuSpec _menu({
  MenuOrigin origin = const MenuOrigin.list(),
  List<int> folders = const [3],
  int tracks = 3,
  bool canReveal = true,
}) {
  final album = albumSummary('Blue', 'Miles', tracks: 3);
  return buildAlbumMenu(
    AlbumMenuData(
      album: album,
      key: albumKeyOf('Blue', 'Miles'),
      ids: trackIds(tracks),
      folders: [for (final n in folders) folderRef('Dir$n', songs: n)],
    ),
    origin,
    env(canReveal: canReveal),
  );
}

void main() {
  test('the header has the edit-cover button, also on the album page', () {
    for (final origin in [const MenuOrigin.list(), const MenuOrigin.own()]) {
      expect(_menu(origin: origin).header.action?.tooltip, 'Edit album cover');
    }
  });

  test('add to playlist takes the album ids and says where they come from', () {
    final spec = _menu();
    expect(
      rowOf(spec, MenuItemId.playlist).action,
      MenuAction.addToPlaylist(
        AddToPlaylistRequest(tracks: trackIds(3), sourceLabel: 'from Blue'),
      ),
    );
    expect(rowOf(spec, MenuItemId.playlist).soon, isFalse);
    expect(rowOf(spec, MenuItemId.playlist).active, isTrue);
  });

  test('add to playlist is disabled for an album without tracks', () {
    final row = rowOf(_menu(tracks: 0), MenuItemId.playlist);
    expect(row.soon, isFalse);
    expect(row.active, isFalse);
  });

  test('rows of an album menu and its queue ids', () {
    final spec = _menu();
    expect(rowIds(spec.groups), [
      MenuItemId.goAlbum,
      MenuItemId.goArtist,
      MenuItemId.goFolder,
      MenuItemId.play,
      MenuItemId.shuffle,
      MenuItemId.playlist,
      MenuItemId.favorite,
      MenuItemId.edit,
      MenuItemId.ai,
      MenuItemId.advanced,
    ]);
    expect(rowIds(spec.advanced), [MenuItemId.hide, MenuItemId.delete]);
    expect(spec.queueIds, trackIds(3));
    expect(spec.header.subtitle, 'Miles · 2000 · 3 songs · 10 min');
    expect(rowOf(spec, MenuItemId.delete).subtitle, '3 files');
    expect(rowOf(spec, MenuItemId.edit).subtitle, '3 songs');
  });

  test('play and shuffle take the album ids with its context', () {
    final spec = _menu();
    final context = PlayContext(
      PlayContextKind.album,
      ref: albumKeyOf('Blue', 'Miles').encode(),
      label: 'Blue',
    );
    expect(
      rowOf(spec, MenuItemId.play).action,
      MenuAction.play(trackIds(3), shuffle: false, context: context),
    );
    expect(
      rowOf(spec, MenuItemId.shuffle).action,
      MenuAction.play(trackIds(3), shuffle: true, context: context),
    );
    expect(rowOf(spec, MenuItemId.favorite).action, isA<RunAction>());
    expect(rowOf(spec, MenuItemId.favorite).enabled, isTrue);
    expect(rowOf(_menu(tracks: 0), MenuItemId.favorite).enabled, isFalse);
  });

  test('dimmed set', () {
    final spec = _menu();
    for (final id in [
      MenuItemId.edit,
      MenuItemId.ai,
      MenuItemId.hide,
      MenuItemId.delete,
    ]) {
      expect(rowOf(spec, id).soon, isTrue, reason: '$id');
    }
  });

  test('own page: no "Go to album", no play, no shuffle', () {
    final spec = _menu(origin: const MenuOrigin.own());
    expect(hasRow(spec, MenuItemId.goAlbum), isFalse);
    expect(hasRow(spec, MenuItemId.play), isFalse);
    expect(hasRow(spec, MenuItemId.shuffle), isFalse);
    expect(hasRow(spec, MenuItemId.goArtist), isTrue);
    expect(
      goLocations(spec),
      isNot(contains(LibraryLocations.album(albumKeyOf('Blue', 'Miles')))),
    );
  });

  test('folders: none, one with reveal button, several as a page', () {
    expect(hasRow(_menu(folders: []), MenuItemId.goFolder), isFalse);
    final one = rowOf(_menu(), MenuItemId.goFolder);
    expect(one.trailing, isNotNull);
    final many = _menu(folders: [2, 1]);
    expect(rowOf(many, MenuItemId.goFolder).subtitle, '3 songs in 2 folders');
    expect(many.pages['folders']!.title, 'Folders · Blue');
    expect(many.pages['folders']!.note, contains('2 folders'));
  });

  test('without a file manager the one-folder row has no reveal button', () {
    expect(
      rowOf(_menu(canReveal: false), MenuItemId.goFolder).trailing,
      isNull,
    );
  });
}
