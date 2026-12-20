import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:hilody/src/library/ui/menus/song_menu.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_ui/hilody_ui.dart' show KIcons;

import 'menu_fixtures.dart';

MenuSpec _base({bool useActionBar = true}) => buildSongMenu(
  SongMenuData(
    info: trackInfo(),
    links: trackLinks(),
    favorite: false,
    selected: false,
    openLyrics: (_) async => false,
  ),
  const MenuOrigin.list(),
  env(),
  useActionBar: useActionBar,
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

  test('leadingGroup is Group 1 (Context) before Save and Lyrics', () {
    final spec = withSongPageRows(
      _base(useActionBar: false),
      l10n: l10n,
      leadingGroup: [
        _row(MenuItemId.sleepTimer),
        _row(MenuItemId.translate),
        _row(MenuItemId.visualEffects),
      ],
      selectRow: false,
      queueButtons: false,
    );
    expect(_ids(spec), [
      [MenuItemId.sleepTimer, MenuItemId.translate, MenuItemId.visualEffects],
      [MenuItemId.favorite, MenuItemId.playlist],
      [MenuItemId.lyrics],
      [MenuItemId.goTo, MenuItemId.copy],
      [MenuItemId.advanced],
    ]);
  });

  test('selectRow false drops Select from body when queueButtons is false', () {
    final spec = withSongPageRows(
      _base(),
      l10n: l10n,
      selectRow: false,
      queueButtons: false,
    );
    final ids = _ids(spec).expand((g) => g);
    expect(ids, isNot(contains(MenuItemId.select)));
    expect(ids, containsAll([MenuItemId.favorite, MenuItemId.playlist]));
  });

  test(
    'queueButtons false clears actionBar and promotes Save/Select to body',
    () {
      expect(_base().queueIds, [TrackId(1)]);
      expect(_base().actionBar, isNotNull);
      final noBar = withSongPageRows(_base(), queueButtons: false, l10n: l10n);
      expect(noBar.queueIds, isEmpty);
      expect(noBar.actionBar, isNull);
      expect(_ids(noBar), [
        [MenuItemId.favorite, MenuItemId.playlist],
        [MenuItemId.lyrics, MenuItemId.select],
        [MenuItemId.goTo, MenuItemId.copy],
        [MenuItemId.advanced],
      ]);
    },
  );

  test('all Now Playing hooks give canonical order: Context · Save · Lyrics · Go/Copy · Advanced', () {
    final spec = withSongPageRows(
      _base(),
      l10n: l10n,
      selectRow: false,
      queueButtons: false,
      leadingGroup: [
        _row(MenuItemId.sleepTimer),
        _row(MenuItemId.translate),
        _row(MenuItemId.visualEffects),
      ],
    );
    expect(_ids(spec).map((g) => g.first), [
      MenuItemId.sleepTimer,
      MenuItemId.favorite,
      MenuItemId.lyrics,
      MenuItemId.goTo,
      MenuItemId.advanced,
    ]);
    expect(_ids(spec).expand((g) => g), isNot(contains(MenuItemId.select)));
    expect(spec.queueIds, isEmpty);
    expect(spec.actionBar, isNull);
  });

  test(
    'selectReplacement takes the Select row place when queueButtons is false',
    () {
      final replacement = _row(MenuItemId.select);
      final spec = withSongPageRows(
        _base(useActionBar: false),
        l10n: l10n,
        queueButtons: false,
        selectReplacement: replacement,
      );
      final all = spec.groups.expand((g) => g).toList();
      expect(all.where((i) => i.id == MenuItemId.select), [replacement]);
    },
  );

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
    expect(spec.actionBar!.selectAction, customAction);
    expect(spec.actionBar!.selected, isTrue);
  });

  test('selectRow false wins over selectReplacement', () {
    final spec = withSongPageRows(
      _base(),
      l10n: l10n,
      queueButtons: false,
      selectRow: false,
      selectReplacement: _row(MenuItemId.select),
    );
    expect(_ids(spec).expand((g) => g), isNot(contains(MenuItemId.select)));
  });

  test('tailGroup is Group 5, after Advanced', () {
    final spec = withSongPageRows(
      _base(),
      l10n: l10n,
      tailGroup: [_row(MenuItemId.removeFromQueue)],
    );
    final ids = _ids(spec);
    expect(ids[ids.length - 2], [MenuItemId.advanced]);
    expect(ids.last, [MenuItemId.removeFromQueue]);
  });

  test('tailGroup goes last when the menu has no Advanced group', () {
    final base = _base();
    final spec = withSongPageRows(
      base.copyWith(
        groups: [
          for (final g in base.groups)
            [
              for (final i in g)
                if (i.id != MenuItemId.advanced) i,
            ],
        ],
      ),
      l10n: l10n,
      tailGroup: [_row(MenuItemId.removeFromQueue)],
    );
    expect(_ids(spec).last, [MenuItemId.removeFromQueue]);
  });

  test(
    'all queue-row hooks together give the canonical queue row menu order',
    () {
      final spec = withSongPageRows(
        _base(),
        l10n: l10n,
        queueButtons: false,
        leadingGroup: [_row(MenuItemId.playThis), _row(MenuItemId.playNext)],
        selectReplacement: _row(MenuItemId.select),
        tailGroup: [_row(MenuItemId.removeFromQueue)],
      );
      final ids = _ids(spec);
      expect(ids, [
        [MenuItemId.playThis, MenuItemId.playNext],
        [MenuItemId.favorite, MenuItemId.playlist],
        [MenuItemId.lyrics, MenuItemId.select],
        [MenuItemId.goTo, MenuItemId.copy],
        [MenuItemId.advanced],
        [MenuItemId.removeFromQueue],
      ]);
      expect(spec.queueIds, isEmpty);
      expect(spec.actionBar, isNull);
    },
  );
}
