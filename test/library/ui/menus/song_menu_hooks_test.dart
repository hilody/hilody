import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/menus/menu_layout.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/song_menu.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_ui/hilody_ui.dart' show KIcons;

import 'menu_fixtures.dart';

MenuSpec _base() => buildSongMenu(
  SongMenuData(
    info: trackInfo(),
    links: trackLinks(),
    favorite: false,
    selected: false,
    openLyrics: (_) async => false,
  ),
  const MenuOrigin.list(),
  env(),
);

MenuItemSpec _row(MenuItemId id) =>
    MenuItemSpec(id, icon: KIcons.lyrics, title: id.name);

List<List<MenuItemId>> _ids(MenuSpec s) => [
  for (final g in s.groups) [for (final i in g) i.id],
];

void main() {
  test('defaults return the spec as it is', () {
    final spec = _base();
    expect(identical(withSongPageRows(spec, l10n: l10n), spec), isTrue);
  });

  for (final movable in [true, false]) {
    test(
      'playlist removal leads and navigation stays outside, move $movable',
      () {
        final spec = withSongPageRows(
          _base(),
          l10n: l10n,
          playlistGroup: [
            if (movable) _row(MenuItemId.playlistMove),
            _row(MenuItemId.playlistRemove),
          ],
        );
        expect(_ids(spec), [
          [MenuItemId.playlistRemove, if (movable) MenuItemId.playlistMove],
          [MenuItemId.lyrics, MenuItemId.select],
          [MenuItemId.goTo],
        ]);
        expect(rowIds(spec.advanced), [
          MenuItemId.copy,
          MenuItemId.edit,
          MenuItemId.hide,
        ]);
      },
    );
  }

  test('history removes first, most played keeps edit outside', () {
    final spec = withSongPageRows(
      _base(),
      l10n: l10n,
      playlistGroup: [
        _row(MenuItemId.songHistory),
        _row(MenuItemId.historyRemove),
      ],
    );
    expect(rowIds(spec.groups), [
      MenuItemId.historyRemove,
      MenuItemId.lyrics,
      MenuItemId.select,
      MenuItemId.songHistory,
      MenuItemId.goTo,
    ]);
    final history = MenuItemSpec(
      MenuItemId.songHistory,
      icon: KIcons.history,
      title: l10n.historyMenuTrackHistory,
      action: const MenuAction.go('/history'),
    );
    final top = withSongPageRows(_base(), l10n: l10n, playlistGroup: [history]);
    expect(rowIds(top.groups), [
      MenuItemId.lyrics,
      MenuItemId.select,
      MenuItemId.songHistory,
      MenuItemId.goTo,
      MenuItemId.edit,
    ]);
    expect(rowOf(top, MenuItemId.songHistory).action, history.action);
  });

  test('Now Playing replaces song ask, promotes lyrics and timer and keeps five rows', () {
    final base = _base();
    final ask = _row(MenuItemId.ai);
    final spec = withSongPageRows(
      base.copyWith(
        advanced: [
          ...base.advanced,
          [_row(MenuItemId.ai), _row(MenuItemId.keepOffline)],
        ],
      ),
      l10n: l10n,
      kind: MenuKind.nowPlaying,
      selectRow: false,
      askRow: false,
      leadingGroup: [
        ask,
        _row(MenuItemId.sleepTimer),
        _row(MenuItemId.translate),
        _row(MenuItemId.hideLyrics),
        _row(MenuItemId.lyricsPlace),
      ],
    );
    expect(rowIds(spec.groups), [
      MenuItemId.translate,
      MenuItemId.hideLyrics,
      MenuItemId.ai,
      MenuItemId.goTo,
      MenuItemId.edit,
    ]);
    expect(rowOf(spec, MenuItemId.ai), same(ask));
    expect(rowIds(spec.advanced), [
      MenuItemId.keepOffline,
      MenuItemId.lyricsPlace,
      MenuItemId.copy,
      MenuItemId.hide,
    ]);
    expect(spec.tiles, [
      MenuItemId.playlist,
      MenuItemId.sleepTimer,
      MenuItemId.lyrics,
    ]);
    expect(spec.tileRows.map((r) => r.id), [
      MenuItemId.lyrics,
      MenuItemId.sleepTimer,
    ]);
    expect(spec.actionBar!.playlistAction, isNotNull);
    expect(spec.actionBar!.favoriteIds, [TrackId(1)]);
  });

  test('desktop without chat shows all five rows and three tiles', () {
    final spec = withSongPageRows(
      _base(),
      l10n: l10n,
      kind: MenuKind.nowPlaying,
      selectRow: false,
      leadingGroup: [_row(MenuItemId.sleepTimer), _row(MenuItemId.translate)],
    );
    expect(rowIds(spec.groups), [
      MenuItemId.translate,
      MenuItemId.goTo,
      MenuItemId.copy,
      MenuItemId.edit,
      MenuItemId.hide,
    ]);
    expect(spec.advanced, isEmpty);
    expect(spec.tiles, [
      MenuItemId.playlist,
      MenuItemId.sleepTimer,
      MenuItemId.lyrics,
    ]);
  });

  test('selectReplacement uses explicit selected flag rather than inferring from icon', () {
    final customAction = MenuAction.run((_) async {});
    final spec = withSongPageRows(
      _base(),
      l10n: l10n,
      selectReplacement: MenuItemSpec(
        MenuItemId.select,
        // Deliberately pass KIcons.select while selected is true to verify
        // selection state is read from the field, not the icon.
        icon: KIcons.select,
        title: 'Custom select',
        selected: true,
        action: customAction,
      ),
    );
    expect(rowOf(spec, MenuItemId.select).action, customAction);
    expect(rowOf(spec, MenuItemId.select).selected, isTrue);
  });

  test('selectRow false wins over selectReplacement', () {
    final spec = withSongPageRows(
      _base(),
      l10n: l10n,
      kind: MenuKind.nowPlaying,
      selectRow: false,
      selectReplacement: _row(MenuItemId.select),
    );
    expect(_ids(spec).expand((g) => g), isNot(contains(MenuItemId.select)));
  });

  test('queue removal moves Keep into Advanced as the sixth row arrives', () {
    final keep = _row(MenuItemId.keepOffline);
    final five = withSongPageRows(
      _base().copyWith(advanced: []),
      l10n: l10n,
      kind: MenuKind.queueSong,
      leadingGroup: [keep],
    );
    expect(rowIds(five.groups), <MenuItemId>[
      .keepOffline,
      .lyrics,
      .select,
      .goTo,
      .edit,
    ]);
    expect(five.advanced, isEmpty);
    final six = withSongPageRows(
      five,
      l10n: l10n,
      kind: MenuKind.queueSong,
      tailGroup: [_row(MenuItemId.removeFromQueue)],
    );
    expect(rowIds(six.groups), <MenuItemId>[
      .removeFromQueue,
      .lyrics,
      .select,
      .goTo,
      .edit,
    ]);
    expect(six.advanced.single.single, same(keep));
  });

  for (final short in [true, false]) {
    test('queue removal leads and select is replaced once, short $short', () {
      final base = _base();
      final replacement = _row(MenuItemId.select);
      final spec = withSongPageRows(
        short ? base.copyWith(advanced: []) : base,
        l10n: l10n,
        kind: MenuKind.queueSong,
        leadingGroup: [_row(MenuItemId.playThis), _row(MenuItemId.playNext)],
        tailGroup: [_row(MenuItemId.removeFromQueue)],
        selectReplacement: replacement,
      );
      expect(_ids(spec), [
        [MenuItemId.removeFromQueue],
        [MenuItemId.lyrics, MenuItemId.select],
        [MenuItemId.goTo, MenuItemId.edit],
      ]);
      expect(
        rowIds(spec.advanced),
        short ? isEmpty : [MenuItemId.copy, MenuItemId.hide],
      );
      expect(spec.tiles, [
        MenuItemId.playThis,
        MenuItemId.playNext,
        MenuItemId.playlist,
      ]);
      expect(spec.tileRows.map((r) => r.id), [
        MenuItemId.playThis,
        MenuItemId.playNext,
      ]);
      expect(
        spec.groups.expand((g) => g).where((r) => r.id == MenuItemId.select),
        [replacement],
      );
      expect(spec.actionBar!.favoriteIds, [TrackId(1)]);
      expect(spec.actionBar!.playlistAction, isNotNull);
    });
  }
}
