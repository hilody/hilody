import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/rendering.dart' show RenderParagraph;
import 'package:flutter/services.dart' show FontLoader;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations_en.dart';
import 'package:hilody/l10n/gen/app_localizations_vi.dart';
import 'package:hilody/src/library/ui/menus/menu_action_runner.dart';
import 'package:hilody/src/library/ui/menus/menu_layout.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_renderer.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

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
    MenuKind.playlist,
    'play shuffle -keepOffline -keepOffline playlistEdit playlistAskAi -copy -playlistDuplicate -playlistExportM3u -playlistExportM3uRelative -playlistRemoveDuplicates -playlistRemoveMissing -playlistDelete',
  ),
  (
    MenuKind.favorites,
    'play shuffle -keepOffline -keepOffline playlistSaveAs goTo -copy -playlistExportM3u -playlistRemoveMissing -playlistClearFavorites',
  ),
  (
    MenuKind.favorites,
    'play shuffle -keepOffline -keepOffline playlistSaveAs -copy -playlistExportM3u -playlistRemoveMissing -playlistClearFavorites',
  ),
  (
    MenuKind.onlineCard,
    'play shuffle library -keepOffline -keepOffline playlistSaveAs goTo -copy -openOnSource',
  ),
  (
    MenuKind.onlinePage,
    'play shuffle library -playlistSaveAs radio goTo -copy -openOnSource',
  ),
  (
    MenuKind.cloudPage,
    'play shuffle library keepOffline keepOffline -playlistSaveAs -goTo -copy',
  ),
  (MenuKind.short, 'play shuffle goTo copy'),
  (
    MenuKind.selection,
    'play shuffle keepOffline keepOffline -ai edit -hide -libraryRemove',
  ),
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
  setUpAll(() async {
    final loader = FontLoader('Nunito');
    for (final face in ['Regular', 'Medium', 'Bold']) {
      loader.addFont(
        Future.value(
          ByteData.sublistView(
            File('assets/fonts/Nunito-$face.ttf').readAsBytesSync(),
          ),
        ),
      );
    }
    await loader.load();
  });
  for (final words in [AppLocalizationsEn(), AppLocalizationsVi()]) {
    test('concise labels in ${words.localeName}', () {
      final vi = words.localeName == 'vi';
      expect(
        words.playlistFavoritedAll(14, 0),
        vi ? 'Đã thêm 14 bài vào Yêu thích' : 'Added 14 to Favorites',
      );
      expect(
        words.libraryAiNotForSong,
        vi
            ? 'Nguồn này không cho dùng với AI'
            : 'This source does not allow AI use',
      );
      expect(
        words.libraryAiNotForSongs,
        vi
            ? 'Nguồn các bài này không cho dùng với AI'
            : 'These sources do not allow AI use',
      );
    });
    for (final (count, scale) in [(4, 1.0), (5, 1.0), (5, 2.0)]) {
      testWidgets(
        '${words.localeName} sheet fits $count rows at $scale for every footer',
        (tester) async {
          tester.view.devicePixelRatio = 1;
          tester.view.physicalSize = const Size(393, 660);
          tester.view.viewPadding = const FakeViewPadding(bottom: 24);
          tester.view.padding = const FakeViewPadding(bottom: 24);
          addTearDown(tester.view.reset);
          final container = ProviderContainer();
          addTearDown(container.dispose);
          await tester.pumpWidget(
            MaterialApp(
              theme: buildHilodyTheme(brightness: Brightness.light),
              builder: (c, child) => MediaQuery(
                data: MediaQuery.of(c)
                    .copyWith(textScaler: TextScaler.linear(scale)),
                child: child!,
              ),
              home: const Scaffold(body: SizedBox.shrink()),
            ),
          );

          final reasons = [
            words.libraryAiNotForSongs,
            words.libraryAiNotForSong,
            words.libraryMenuNoAlbum,
            words.libraryMenuNoArtist,
            words.libraryVariousArtists,
            words.libraryInfoMissingTitle,
            words.tagEditNothing,
            words.libraryNothingToPlay,
            words.libraryRowCannotPlay,
          ];
          final path = '/Music/After Hours/The Weeknd/' * 4;
          for (final kind in MenuKind.values) {
            final root = tester.element(find.byType(Scaffold));
            final navigator = Navigator.of(root);
            final runner = MenuActionRunner(container, root);
            final reason = reasons[kind.index % reasons.length];
            final rows = [
              for (var i = 0; i < count; i++)
                MenuItemSpec(
                  MenuItemId.goTo,
                  key: i,
                  icon: KIcons.play,
                  title: 'Track $i',
                  enabled: i != 0,
                  subtitle: i == 0 ? reason : path,
                ),
            ];
            final spec = MenuSpec(
              header: MenuHeader(
                image: MenuImage.tile,
                title: 'After Hours ' * 12,
                subtitle: path,
                note: path,
              ),
              groups: [
                rows.take(1).toList(),
                rows.skip(1).take(2).toList(),
                rows.skip(3).toList(),
              ],
              tiles: _tiles(kind),
              tileRows: _tiles(kind)
                  .map(
                    (id) => MenuItemSpec(
                      id,
                      icon: KIcons.play,
                      title: id.name,
                      action: MenuAction.run((_) async {}),
                    ),
                  )
                  .toList(),
              advanced: [
                [_row(MenuItemId.delete)],
              ],
            );
            final page = renderMenu(spec, words, runner);
            expect(page.actions, hasLength(4));
            expect(
              page.actions.last.opens!.opens!.groups.single.single.title,
              'delete',
            );
            final closed = showKLayeredMenu(root, root: page);
            await tester.pumpAndSettle();
            final position = tester
                .state<ScrollableState>(find.byType(Scrollable))
                .position;
            expect(
              position.maxScrollExtent,
              scale == 1 ? equals(0) : greaterThan(0),
              reason: '$kind',
            );
            final line = find.text(reason);
            expect(
              tester.widget<Text>(line).maxLines,
              count == 5 && scale == 1 ? 1 : null,
            );
            expect(
              tester.renderObject<RenderParagraph>(line).didExceedMaxLines,
              isFalse,
              reason: reason,
            );
            navigator.pop();
            await tester.pumpAndSettle();
            await closed;
          }
        },
      );
    }
  }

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

  test('"Listen on another source" tops Advanced and moves no other row', () {
    final five = [
      MenuItemId.library,
      MenuItemId.lyrics,
      MenuItemId.select,
      MenuItemId.goTo,
      MenuItemId.copy,
    ];
    for (final kind in [MenuKind.short, MenuKind.song]) {
      final plain = placeMenu(_spec([for (final id in five) _row(id)]), kind);
      final result = placeMenu(
        _spec([_row(MenuItemId.otherSource), for (final id in five) _row(id)]),
        kind,
      );
      expect(result.groups.map(rowIdsOfGroup), plain.groups.map(rowIdsOfGroup));
      expect(result.advanced.map(rowIdsOfGroup), [
        ['otherSource'],
      ]);
    }
    final six = placeMenu(
      _spec([
        for (final id in [...five, MenuItemId.ai, MenuItemId.otherSource])
          _row(id),
      ]),
      MenuKind.song,
    );
    expect(six.advanced.first.map((r) => r.id), [MenuItemId.otherSource]);
    expect(six.advanced.length, greaterThan(1));
  });
}

List<String> rowIdsOfGroup(List<MenuItemSpec> group) =>
    group.map((r) => r.id.name).toList();
