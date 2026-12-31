import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/l10n/gen/app_localizations.dart';
import 'package:hilody/src/library/domain/browse/folder_tree.dart';
import 'package:hilody/src/library/domain/browse/list_view_prefs.dart';
import 'package:hilody/src/library/domain/playlists/playlist_models.dart';
import 'package:hilody/src/library/ui/folders/folder_locations.dart';
import 'package:hilody/src/library/ui/folders/folder_place.dart';
import 'package:hilody/src/library/ui/folders/folders_view_switch.dart';
import 'package:hilody/src/library/ui/menus/folder_menu.dart';
import 'package:hilody/src/library/ui/menus/menu_model.dart';
import 'package:hilody/src/library/ui/menus/menu_origin.dart';
import 'package:material_ui/material_ui.dart';

import '../../../support/icon_button_finders.dart';
import 'menu_fixtures.dart';

MenuSpec _menu({
  MenuOrigin origin = const MenuOrigin.list(),
  String key = 'Jazz',
  int subfolders = 2,
  int direct = 3,
  bool flat = false,
  bool canReveal = true,
  String? excludeKey,
  int durationMs = 5400000,
}) => buildFolderMenu(
  FolderMenuData(
    folder: LocalFolderRoot(musicFolder),
    key: key,
    name: key.isEmpty ? 'Music' : key.split('/').last,
    ids: trackIds(flat ? direct : 8),
    directIds: trackIds(direct),
    subfolders: subfolders,
    durationMs: durationMs,
    excludeKey: excludeKey,
    flat: flat,
  ),
  origin,
  env(canReveal: canReveal),
);

void main() {
  testWidgets('open folders have a menu in tree and flat views', (t) async {
    final root = buildFolderTrees(
      [musicFolder],
      [(sourceId: 1, locator: 'Jazz/song.mp3', coverKey: null)],
    ).single;
    final node = root.nodeAt('Jazz')!;
    for (final view in FolderView.values) {
      final key = (location: FolderLocation.top, view: view, compact: false);
      final place = view == FolderView.tree
          ? LevelPlace(root, node, multiRoot: false)
          : FlatOpenPlace(root, node);
      await t.pumpWidget(
        ProviderScope(
          key: ValueKey(view),
          overrides: [
            folderPlaceProvider(key).overrideWithValue(AsyncData(place)),
          ],
          child: MaterialApp(
            localizationsDelegates: AppLocalizations.localizationsDelegates,
            home: Scaffold(
              body: FoldersViewSwitch(placeKey: key, open: (_) {}),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();
      expect(byIconButton(l10n.libraryMenuMore), findsOneWidget);
    }
  });
  test('without direct songs all five rows stay outside', () {
    final spec = _menu(direct: 0);
    expect(rowIds(spec.groups), <MenuItemId>[
      .play,
      .shuffle,
      .goTo,
      .copy,
      .exclude,
    ]);
    expect(spec.advanced, isEmpty);
  });
  test('a folder menu has no cover button', () {
    expect(_menu().header.action, isNull);
  });

  test('add to playlist takes the same ids as Play and the folder name', () {
    final spec = _menu();
    expect(
      spec.actionBar!.playlistAction,
      MenuAction.addToPlaylist(
        AddToPlaylistRequest(tracks: trackIds(8), sourceLabel: 'from Jazz'),
      ),
    );
    expect(
      (rowOf(spec, MenuItemId.play).action as PlayAction).ids,
      trackIds(8),
    );
    expect(spec.actionBar!.favoriteDisabledReason, isNotNull);
  });

  test('tree view with songs and subfolders', () {
    final spec = _menu();
    expect(rowIds(spec.groups), [
      MenuItemId.play,
      MenuItemId.shuffle,
      MenuItemId.playDirect,
      MenuItemId.goTo,
    ]);
    expect(rowOf(spec, MenuItemId.play).subtitle, 'Includes subfolders');
    expect(
      rowOf(spec, MenuItemId.playDirect).subtitle,
      '3 songs, without subfolders',
    );
    expect(rowOf(spec, MenuItemId.playDirect).action, isA<PlayAction>());
    expect(
      (rowOf(spec, MenuItemId.playDirect).action as PlayAction).ids,
      trackIds(3),
    );
    expect(spec.header.subtitle, '2 folders');
    expect(spec.header.note, '8 songs • 1 h 30 min');
    expect(spec.queueIds, trackIds(8));
    expect(rowIds(spec.advanced), [MenuItemId.copy, MenuItemId.exclude]);
  });

  test('go row opens the level and has the reveal button', () {
    final row = rowOf(_menu(), MenuItemId.goTo);
    expect(
      row.action,
      MenuAction.go(
        const FolderLocation(sourceUid: sourceUid, key: 'Jazz').path,
      ),
    );
    expect(row.trailing!.action, const MenuAction.reveal('/home/u/Music/Jazz'));
    expect(row.subtitle, '/home/u/Music/Jazz');
  });

  test('no subfolders: plain Play, no "only this folder"', () {
    final spec = _menu(subfolders: 0);
    expect(rowOf(spec, MenuItemId.play).subtitle, isNull);
    expect(hasRow(spec, MenuItemId.playDirect), isFalse);
  });

  test('flat view counts its own songs only', () {
    final spec = _menu(flat: true, direct: 4);
    expect(hasRow(spec, MenuItemId.playDirect), isFalse);
    expect(rowOf(spec, MenuItemId.play).subtitle, isNull);
    expect(spec.queueIds, trackIds(4));
    expect(spec.header.subtitle, '');
    expect(spec.header.note, '4 songs • 1 h 30 min');
    expect(
      (rowOf(spec, MenuItemId.goTo).action as GoAction).location,
      contains('view=flat'),
    );
  });

  test('exclude is real, with a display path, and not on a root', () {
    final row = rowOf(_menu(key: 'Jazz/Blue'), MenuItemId.exclude);
    expect(row.soon, isFalse);
    expect(
      row.action,
      MenuAction.exclude(
        musicFolder,
        'Jazz/Blue',
        displayPath: 'Music/Jazz/Blue',
      ),
    );
    final root = _menu(key: '');
    expect(hasRow(root, MenuItemId.exclude), isFalse);
    expect(hasRow(root, MenuItemId.advanced), isFalse);
    expect(root.advanced, isEmpty);
    final copyRows = root.pages[copyPageKey]!.groups.single;
    expect(
      copyRows.map((r) => r.action),
      contains(const MenuAction.copy('/home/u/Music')),
    );
  });

  test('no subfolders: the header says so', () {
    expect(_menu(subfolders: 0).header.subtitle, 'No subfolders');
  });

  test('a chain row excludes its first folder and names it', () {
    final spec = _menu(key: 'Jazz/Blue', excludeKey: 'Jazz');
    final row = rowOf(spec, MenuItemId.exclude);
    expect(row.title, 'Exclude “Jazz” from library');
    expect(
      row.action,
      MenuAction.exclude(musicFolder, 'Jazz', displayPath: 'Music/Jazz'),
    );
    // The rest of the menu stays on the last folder.
    expect(spec.header.title, 'Blue');
    final copyRows = spec.pages[copyPageKey]!.groups.single;
    expect(
      copyRows.map((r) => r.action),
      contains(const MenuAction.copy('/home/u/Music/Jazz/Blue')),
    );
  });

  test('own page: play actions outside and reveal in Advanced', () {
    final spec = _menu(origin: const MenuOrigin.own());
    expect(hasRow(spec, MenuItemId.goTo), isFalse);
    expect(
      rowOf(spec, MenuItemId.reveal).action,
      const MenuAction.reveal('/home/u/Music/Jazz'),
    );
    expect(rowIds(spec.advanced), <MenuItemId>[.copy, .reveal, .exclude]);
    expect(rowIds(spec.groups), <MenuItemId>[.play, .shuffle, .playDirect]);
    expect(hasRow(spec, MenuItemId.play), isTrue);
    expect(hasRow(spec, MenuItemId.shuffle), isTrue);
    expect(hasRow(spec, MenuItemId.playDirect), isTrue);
  });

  test('without a file manager the reveal row is hidden', () {
    final spec = _menu(origin: const MenuOrigin.own(), canReveal: false);
    expect(hasRow(spec, MenuItemId.reveal), isFalse);
    expect(rowOf(_menu(canReveal: false), MenuItemId.goTo).trailing, isNull);
  });

  test('cloud folders never offer Exclude or Reveal', () {
    const cloudRoot = CloudFolderRoot(
      sourceId: 9,
      sourceUid: 'dav1',
      kind: 'webdav',
      accountName: 'Nextcloud',
      folderKey: 'Music/Albums',
      displayPath: 'Music/Albums',
    );
    MenuSpec cloudMenu({
      MenuOrigin origin = const MenuOrigin.list(),
      String? excludeKey,
    }) => buildFolderMenu(
      FolderMenuData(
        folder: cloudRoot,
        key: 'Music/Albums/Adele',
        name: 'Adele',
        ids: trackIds(4),
        directIds: trackIds(2),
        subfolders: 1,
        durationMs: 600000,
        excludeKey: excludeKey,
      ),
      origin,
      env(canReveal: true),
    );

    final listSpec = cloudMenu();
    expect(hasRow(listSpec, MenuItemId.exclude), isFalse);
    expect(rowOf(listSpec, MenuItemId.goTo).trailing, isNull);
    expect(
      hasRow(cloudMenu(excludeKey: 'Music/Albums/Adele'), MenuItemId.exclude),
      isFalse,
    );

    final ownSpec = cloudMenu(origin: const MenuOrigin.own());
    expect(hasRow(ownSpec, MenuItemId.exclude), isFalse);
    expect(hasRow(ownSpec, MenuItemId.reveal), isFalse);
    expect(hasRow(ownSpec, MenuItemId.goTo), isFalse);
  });
}
