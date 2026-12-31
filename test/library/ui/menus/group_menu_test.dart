import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_ui/hilody_ui.dart' show KIcons;
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/ui/browse/group_play.dart';
import 'package:hilody/src/library/ui/library_locations.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/library/ui/menus/group_menu.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';

import 'menu_fixtures.dart';

MenuSpec _menu(
  GroupMenuKind kind, {
  MenuOrigin origin = const MenuOrigin.list(),
  String? key = 'indie',
  int albums = 7,
  String artist = 'X',
}) => buildGroupMenu(
  GroupMenuData(
    kind: kind,
    key: key,
    name: kind == GroupMenuKind.genre ? 'Indie' : 'Vietnamese',
    ids: trackIds(5),
    albums: [for (var i = 0; i < albums; i++) albumSummary('A$i', artist)],
    folders: [folderRef('One')],
    durationMs: 600000,
  ),
  origin,
  env(),
);

void main() {
  test('a genre or language menu has no cover button', () {
    expect(_menu(GroupMenuKind.genre).header.action, isNull);
    expect(_menu(GroupMenuKind.language).header.action, isNull);
  });

  test('add to playlist takes the genre and language ids and names', () {
    expect(
      _menu(GroupMenuKind.genre).actionBar!.playlistAction,
      MenuAction.addToPlaylist(
        AddToPlaylistRequest(tracks: trackIds(5), sourceLabel: 'from Indie'),
      ),
    );
    final language = _menu(GroupMenuKind.language, key: 'vie').actionBar!;
    expect(
      language.playlistAction,
      MenuAction.addToPlaylist(
        AddToPlaylistRequest(
          tracks: trackIds(5),
          sourceLabel: 'from Vietnamese',
        ),
      ),
    );
  });

  test('genre rows: canonical order without split and with three tiles', () {
    final spec = _menu(GroupMenuKind.genre);
    expect(rowIds(spec.groups), [
      MenuItemId.play,
      MenuItemId.shuffle,
      MenuItemId.goTo,
      MenuItemId.copy,
    ]);
    expect(spec.advanced, isEmpty);
    expect(hasRow(spec, MenuItemId.split), isFalse);
    expect(spec.tiles, [
      MenuItemId.playNext,
      MenuItemId.queueAppend,
      MenuItemId.playlist,
    ]);
    expect(spec.actionBar?.kind, MenuBarKind.collection);
    expect(spec.header.subtitle, '1 artist · 7 albums');
    expect(spec.header.note, '5 songs • 10 min');
    expect(rowOf(spec, MenuItemId.copy).icon, KIcons.copy);
    expect(spec.queueIds, trackIds(5));
  });

  test('a genre leaves out an artist count it cannot know', () {
    // A Various Artists album has no album artist.
    expect(
      _menu(GroupMenuKind.genre, albums: 1, artist: '').header.subtitle,
      '1 album',
    );
    expect(_menu(GroupMenuKind.genre, albums: 0).header.subtitle, 'No album');
  });

  test('albums and folders appear inside the Go to sub-page', () {
    final spec = _menu(GroupMenuKind.genre);
    expect(rowOf(spec, MenuItemId.goTo).page, goToPageKey);
    final rows = spec.pages[goToPageKey]!.groups.single;
    // 1 self (genre) + 7 albums + 1 folder = 9 destinations.
    expect(rows, hasLength(9));
  });

  test('language rows omit unavailable detection settings', () {
    final spec = _menu(GroupMenuKind.language, key: 'vie');
    expect(rowIds(spec.groups), [
      MenuItemId.play,
      MenuItemId.shuffle,
      MenuItemId.goTo,
      MenuItemId.copy,
    ]);
    expect(spec.advanced, isEmpty);
    expect(hasRow(spec, MenuItemId.languageSettings), isFalse);
    expect(spec.tiles, [
      MenuItemId.playNext,
      MenuItemId.queueAppend,
      MenuItemId.playlist,
    ]);
    expect(spec.header.subtitle, '');
    expect(spec.header.note, '5 songs • 10 min');
    expect(rowOf(spec, MenuItemId.copy).icon, KIcons.copy);
  });

  test('the unknown language header says it has no language tag', () {
    final spec = _menu(GroupMenuKind.language, key: null);
    expect(spec.header.subtitle, 'No language tag');
    expect(spec.header.note, '5 songs • 10 min');
  });

  test('own page hides the kind link, play and shuffle', () {
    for (final kind in GroupMenuKind.values) {
      final spec = _menu(kind, origin: const MenuOrigin.own(), key: 'k');
      expect(hasRow(spec, MenuItemId.goGenre), isFalse);
      expect(hasRow(spec, MenuItemId.goLanguage), isFalse);
      expect(hasRow(spec, MenuItemId.play), isFalse);
      expect(hasRow(spec, MenuItemId.shuffle), isFalse);
      expect(
        goLocations(spec),
        isNot(
          contains(
            kind == GroupMenuKind.genre
                ? LibraryLocations.genre('k')
                : LibraryLocations.language('k'),
          ),
        ),
      );
    }
  });

  test('the language without a code still links to its page', () {
    final spec = _menu(GroupMenuKind.language, key: null);
    expect(goLocations(spec), contains(LibraryLocations.language(null)));
  });

  test('Play carries the play context of the page, `_unknown` for no code', () {
    final unknown = _menu(GroupMenuKind.language, key: null);
    expect(
      rowOf(unknown, MenuItemId.play).action,
      MenuAction.play(
        trackIds(5),
        shuffle: false,
        context: languagePlayContext(null, 'Vietnamese'),
      ),
    );
    final play = rowOf(unknown, MenuItemId.play).action as PlayAction;
    expect(play.context.ref, '_unknown');
    expect(play.context.kind, PlayContextKind.language);
    final genre = rowOf(_menu(GroupMenuKind.genre), MenuItemId.play).action;
    expect((genre as PlayAction).context, genrePlayContext('indie', 'Indie'));
  });
}
