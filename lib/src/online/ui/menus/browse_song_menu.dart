import 'package:flutter/foundation.dart' show ValueListenable, VoidCallback;
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/menus/copy_menu.dart';
import '../../../library/ui/menus/go_to_menu.dart';
import '../../../library/ui/menus/menu_layout.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../playback/ui/track_block.dart';

/// Where a browsed song stands with the library.
enum BrowseLibraryState {
  /// No row about it (a live station, a source scanned by folder).
  none,

  /// Could not be read: the row stays, dimmed.
  unknown,
  outside,
  inside,
}

/// What the rows both kinds of browsed song have do once chosen. The menu has
/// closed by then (except adding ♥, which toggles in place); each gets the
/// root navigator's context.
class BrowseSongActions {
  const BrowseSongActions({
    required this.setFavorite,
    required this.addToPlaylist,
    this.loadForPlaylist,
    required this.addToLibrary,
    required this.removeFromLibrary,
    required this.playNext,
    required this.enqueue,
  });

  /// Adds the song to Favorites or takes it out.
  final Future<void> Function(BuildContext context, {required bool on})
  setFavorite;
  final Future<bool> Function(BuildContext context) addToPlaylist;

  /// Instead of [addToPlaylist], for a song whose row takes a lookup; see
  /// [MenuActionBarSpec.playlistLoad].
  final Future<Future<bool> Function(BuildContext context)?> Function()?
  loadForPlaylist;
  final Future<void> Function(BuildContext context) addToLibrary;
  final Future<void> Function(BuildContext context) removeFromLibrary;
  final VoidCallback playNext;
  final VoidCallback enqueue;
}

/// The menu of a browsed song, plugin or cloud. It never has more than five
/// rows: library, [keep], [source], go to and copy. The footer is Next, Queue
/// and Playlist, and the heart sits in the header.
MenuSpec buildBrowseSongMenu({
  required AppLocalizations l10n,
  required MenuHeader header,
  required List<GoDestination> goTo,
  required List<CopyField> copy,
  required bool? favorite,
  ValueListenable<bool>? favoriteLive,
  required BrowseLibraryState library,
  required BrowseSongActions actions,
  TrackBlock? block,
  List<MenuItemSpec> source = const [],
  List<MenuItemSpec> keep = const [],
}) {
  final goResult = buildGoToRow(l10n, goTo);
  final copyResult = buildCopyRow(l10n, copy);
  final pages = <String, MenuPageSpec>{
    if (goResult.page != null) goToPageKey: goResult.page!,
    if (copyResult.page != null) copyPageKey: copyResult.page!,
  };

  final unknown = library == BrowseLibraryState.unknown;
  final saveGroup = <MenuItemSpec>[
    if (unknown || library == BrowseLibraryState.outside)
      MenuItemSpec(
        MenuItemId.library,
        icon: KIcons.addToLibrary,
        title: l10n.libraryMenuAddToLibrary,
        enabled: !unknown,
        action: unknown ? null : MenuAction.run(actions.addToLibrary),
      ),
    ...keep,
  ];
  final removeGroup = <MenuItemSpec>[
    if (library == BrowseLibraryState.inside)
      MenuItemSpec(
        MenuItemId.libraryRemove,
        icon: KIcons.removeFromLibrary,
        title: l10n.libraryMenuRemoveFromLibrary,
        action: MenuAction.run(actions.removeFromLibrary),
      ),
  ];
  final goCopyGroup = <MenuItemSpec>[?goResult.row, ?copyResult.row];

  final bar = MenuActionBarSpec(
    kind: MenuBarKind.song,
    playNext: actions.playNext,
    playNextDisabledReason: block?.queueDisabledReason,
    enqueueDisabledReason: block?.queueDisabledReason,
    enqueue: actions.enqueue,
    favoriteOn: favorite == true,
    favoriteLive: favoriteLive,
    favoriteDisabledReason: favorite == null
        ? l10n.libraryMenuBarStatusUnknown
        : null,
    favoriteToggle: favorite == null
        ? null
        : (currentOn) =>
              MenuAction.run((ctx) => actions.setFavorite(ctx, on: !currentOn)),
    playlistAction: actions.loadForPlaylist == null
        ? MenuAction.runOver(actions.addToPlaylist)
        : null,
    playlistLoad: actions.loadForPlaylist,
  );

  final spec = MenuSpec(
    header: header,
    groups: [saveGroup, source, goCopyGroup, removeGroup],
    pages: pages,
    actionBar: bar,
    favoriteClosesWhenOn: true,
    // Unfavoriting a song that was only saved by its ♥ drops it: close.
    favoriteClosesWhenOff: library == BrowseLibraryState.outside,
  );
  return placeMenu(spec, MenuKind.short);
}
