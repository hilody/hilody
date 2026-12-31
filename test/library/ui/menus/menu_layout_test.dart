import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/menus/menu_layout.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody_ui/hilody_ui.dart';

// In display order. A minus marks a row moved into Advanced above five.
const _cases = [
  (MenuKind.song, 'lyrics select ai goTo -copy edit -reveal -hide'),
  (
    MenuKind.song,
    'library lyrics select goTo -copy -openOnSource -libraryRemove',
  ),
  (MenuKind.cloudSong, 'keepOffline lyrics select -ai goTo -copy edit -hide'),
  (
    MenuKind.cloudSong,
    'library keepOffline lyrics select goTo -copy -libraryRemove',
  ),
  (
    MenuKind.playlistSong,
    'playlistRemove playlistMove -keepOffline lyrics select -ai goTo -copy -edit -openOnSource -libraryRemove',
  ),
  (
    MenuKind.historySong,
    'historyRemove -library -keepOffline lyrics select -ai songHistory goTo -copy -openOnSource -libraryRemove',
  ),
  (
    MenuKind.historySong,
    'historyRemove lyrics select -ai songHistory goTo -copy -edit -hide',
  ),
  (
    MenuKind.mostPlayedSong,
    '-keepOffline lyrics select -ai songHistory goTo -copy edit -openOnSource -hide',
  ),
  (
    MenuKind.mostPlayedSong,
    'library -keepOffline lyrics select songHistory goTo -copy -libraryRemove',
  ),
  (
    MenuKind.nowPlaying,
    'translate hideLyrics -keepOffline ai -lyricsPlace goTo -copy edit -openOnSource -hide',
  ),
  (
    MenuKind.nowPlaying,
    'translate showLyrics library -keepOffline ai -lyricsPlace goTo -copy -libraryRemove',
  ),
  (
    MenuKind.queueSong,
    'removeFromQueue -keepOffline lyrics select -ai goTo -copy edit -openOnSource -hide',
  ),
  (
    MenuKind.queueSong,
    'removeFromQueue library -keepOffline lyrics select goTo -copy -libraryRemove',
  ),
  (
    MenuKind.album,
    'play shuffle -keepOffline -keepOffline ai goTo -copy edit -hide -libraryRemove',
  ),
  (MenuKind.artist, 'play shuffle ai goAlbum goTo -copy -hide -libraryRemove'),
  (MenuKind.folder, 'play shuffle playDirect goTo -copy -reveal -exclude'),
  (
    MenuKind.playlist,
    'play shuffle -keepOffline -keepOffline playlistEdit playlistAskAi goTo -copy -playlistDuplicate -playlistExportM3u -playlistExportM3uRelative -playlistRemoveDuplicates -playlistRemoveMissing -playlistDelete',
  ),
  (
    MenuKind.playlistPage,
    '-keepOffline -keepOffline playlistEdit playlistAskAi copy playlistDuplicate playlistExportM3u -playlistExportM3uRelative -playlistRemoveDuplicates -playlistRemoveMissing -playlistDelete',
  ),
  (
    MenuKind.favorites,
    'play shuffle -keepOffline -keepOffline playlistSaveAs goTo -copy -playlistExportM3u -playlistRemoveMissing -playlistClearFavorites',
  ),
  (
    MenuKind.favoritesPage,
    '-keepOffline -keepOffline playlistSaveAs copy playlistExportM3u playlistRemoveMissing playlistClearFavorites',
  ),
  (
    MenuKind.onlineCard,
    'play shuffle library -keepOffline -keepOffline playlistSaveAs goTo -copy -openOnSource',
  ),
  (
    MenuKind.onlinePage,
    'library keepOffline keepOffline playlistSaveAs goTo -copy -openOnSource',
  ),
  (
    MenuKind.onlinePage,
    'library playlistSaveAs radio goTo -copy -openOnSource',
  ),
  (MenuKind.short, 'play shuffle goTo copy'),
  (MenuKind.short, 'shuffle keepOffline keepOffline ai hide'),
  (MenuKind.short, 'library radio goTo copy openOnSource'),
  (MenuKind.short, 'play shuffle goTo copy openOnSource'),
  (
    MenuKind.savedQueue,
    'shuffle playlistExportM3u playlistRemoveMissing playlistDelete',
  ),
  (MenuKind.listPage, 'link playlistExportM3u historyClear'),
  (MenuKind.listPage, 'link historyClear'),
  (MenuKind.listPage, 'playlistExportM3u'),
];

List<MenuItemId> _tiles(MenuKind kind) => (switch (kind) {
  MenuKind.nowPlaying => 'playlist sleepTimer lyrics',
  MenuKind.queueSong => 'playThis playNext playlist',
  MenuKind.savedQueue => 'play queueAppend playlist',
  MenuKind.listPage => 'play shuffle playlist',
  _ => 'playNext queueAppend playlist',
}).split(' ').map(MenuItemId.values.byName).toList();

MenuItemSpec _row(MenuItemId id, {bool soon = false}) =>
    MenuItemSpec(id, icon: KIcons.play, title: id.name, soon: soon);
MenuSpec _spec(List<MenuItemSpec> rows) => MenuSpec(
  header: const MenuHeader(image: MenuImage.tile, title: 'Title'),
  groups: [rows],
);

void main() {
  test(
    'every kind has examples',
    () => expect(_cases.map((e) => e.$1).toSet(), MenuKind.values.toSet()),
  );
  for (final (kind, example) in _cases) {
    test('$kind places $example', () {
      final words = example.split(' ');
      final outer = {
        for (final w in words)
          if (!w.startsWith('-')) w,
      };
      final rows = [
        for (final w in words)
          _row(MenuItemId.values.byName(w.replaceFirst('-', ''))),
      ];
      final tiles = _tiles(kind);
      final slots = tiles.map((id) => _row(id)).toList();
      void check(List<MenuItemSpec> input) {
        final inner = input.where(
          (r) => input.length > 5 && !outer.contains(r.id.name),
        );
        final root = input.where((r) => !inner.contains(r));
        final spec = _spec([
          _row(MenuItemId.advanced),
          ...slots.reversed,
          _row(MenuItemId.delete, soon: true),
          ...{for (final r in input.reversed) r.id}
              .expand((id) => input.where((r) => r.id == id)),
        ]);
        if (input.length > 5 &&
            [
              MenuKind.short,
              MenuKind.savedQueue,
              MenuKind.listPage,
            ].contains(kind)) {
          expect(() => placeMenu(spec, kind), throwsAssertionError);
          return;
        }
        final result = placeMenu(spec, kind);
        expect(result.tiles, tiles);
        expect(result.tileRows, unorderedEquals(slots));
        expect(root.length, lessThanOrEqualTo(5));
        expect(result.groups.expand((g) => g), root);
        expect(result.advanced.expand((g) => g), inner);
        final again = placeMenu(result, kind);
        expect(again.groups, result.groups);
        expect(again.advanced, result.advanced);
        expect(again.tileRows, result.tileRows);
      }

      check(rows);
      for (final count in [5, 6]) {
        check([
          ...rows.take(count),
          for (int i = rows.length; i < count; i++) _row(MenuItemId.delete),
        ]);
      }
      if (rows.length > 6) {
        for (final r in rows) {
          check([...rows]..remove(r));
        }
      }
    });
  }
  test('equal ids stay in input order across merged sources and groups follow meaning', () {
    final a = _row(MenuItemId.keepOffline), b = _row(MenuItemId.keepOffline);
    final result = placeMenu(
      _spec([_row(MenuItemId.copy), a, _row(MenuItemId.play)]).copyWith(
        advanced: [
          [b],
        ],
        tileRows: [_row(MenuItemId.shuffle)],
      ),
      MenuKind.album,
    );
    expect(result.groups.map(rowIdsOfGroup), [
      ['play', 'shuffle'],
      ['keepOffline', 'keepOffline'],
      ['copy'],
    ]);
    expect(result.groups[1], [a, b]);
  });
}

List<String> rowIdsOfGroup(List<MenuItemSpec> group) =>
    group.map((r) => r.id.name).toList();
