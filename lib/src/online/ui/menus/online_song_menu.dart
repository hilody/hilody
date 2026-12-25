import 'package:flutter/foundation.dart' show ValueListenable, VoidCallback;
import 'package:flutter/widgets.dart' show BuildContext;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/menus/copy_menu.dart';
import '../../../library/ui/menus/go_to_menu.dart';
import '../../../library/ui/menus/menu_items.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../library/ui/menus/song_menu_header.dart';
import '../../../library/ui/menus/web_link_rows.dart';
import '../../../media/domain/track_art.dart';
import '../../../playback/ui/track_block.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_capabilities.dart';
import '../rows/online_card_cover.dart' show onlineCardCoverRef;

/// What the rows of an online song menu do once chosen. The menu has closed
/// by then (except adding ♥, which toggles in place); each gets the root
/// navigator's context.
class OnlineSongMenuActions {
  const OnlineSongMenuActions({
    required this.setFavorite,
    required this.addToPlaylist,
    required this.addToLibrary,
    required this.removeFromLibrary,
    required this.goArtist,
    required this.openLink,
    required this.playNext,
    required this.enqueue,
    this.radio,
  });

  /// Adds the song to Favorites or takes it out.
  final Future<void> Function(BuildContext context, {required bool on})
  setFavorite;
  final Future<bool> Function(BuildContext context) addToPlaylist;
  final Future<void> Function(BuildContext context) addToLibrary;
  final Future<void> Function(BuildContext context) removeFromLibrary;
  final Future<void> Function(BuildContext context, CardRef artist) goArtist;
  final Future<void> Function(BuildContext context) openLink;
  final VoidCallback playNext;
  final VoidCallback enqueue;

  /// Starts a radio from the song; null when the plugin has no `related`.
  final Future<void> Function(BuildContext context)? radio;
}

/// Every artist of [card] that has a plugin id different from [ownArtistId]
/// (deduplicated by id), or empty when the plugin has no artist page.
List<CardRef> menuArtistsOf(
  OnlineCard card,
  OnlineCapabilities capabilities, {
  String? ownArtistId,
}) {
  if (!capabilities.artist) return const [];
  final seen = <String>{};
  final out = <CardRef>[];
  for (final a in card.artists) {
    final id = a.id;
    if (id == null || id.isEmpty || id == ownArtistId || !seen.add(id)) {
      continue;
    }
    out.add(a);
  }
  return out;
}

/// The menu of an online plugin song card (O) in the fixed group order:
///
/// - Group 2 (Save): "Add to library" when [card.duration] != null and not
///   yet in library (disabled when [inLibrary] is null).
/// - Group 3b (Go to + Copy): all eligible artists + Copy (Artist – Title,
///   Title, Artist, Album, Link <source> when [canCopyLink]).
/// - Group 4 (Advanced ›): A1 Source (Start radio, Open on <source>),
///   A4 Remove ("Remove from library" when [inLibrary] == true).
/// - Sticky 5-slot action bar: Next · Queue · Favorite (in-place toggle;
///   unfavoriting closes menu to confirm) · Playlist · Select (disabled).
MenuSpec buildOnlineSongMenu({
  required AppLocalizations l10n,
  required String installId,
  required OnlineCard card,
  required String sourceName,
  required bool? favorite,
  ValueListenable<bool>? favoriteLive,
  required bool? inLibrary,
  required List<CardRef> artists,
  required bool canCopyLink,
  required OnlineSongMenuActions actions,
  TrackBlock? block,
}) {
  final radio = actions.radio;

  final goResult = buildGoToRow(l10n, [
    for (final a in artists)
      GoDestination(
        kind: GoDestKind.artist,
        name: a.name,
        action: MenuAction.run((ctx) => actions.goArtist(ctx, a)),
      ),
  ]);

  final artistText = card.artists.isNotEmpty
      ? card.artists.map((a) => a.name).join(', ')
      : card.artist;
  final copyResult = buildCopyRow(
    l10n,
    songCopyFields(
      title: card.title,
      artist: artistText,
      album: card.album?.name,
      webLink: canCopyLink ? card.webUrl : null,
      sourceName: sourceName,
    ),
  );

  final pages = <String, MenuPageSpec>{
    if (goResult.page != null) goToPageKey: goResult.page!,
    if (copyResult.page != null) copyPageKey: copyResult.page!,
  };

  // Advanced: A1 Source (Radio, Open on <source>) · A4 Remove (Remove from library).
  final sourceGroup = <MenuItemSpec>[
    if (radio != null)
      MenuItemSpec(
        MenuItemId.radio,
        icon: KIcons.startRadio,
        title: l10n.onlineStartRadio,
        subtitle: l10n.onlineStartRadioHint(sourceName),
        action: MenuAction.run(radio),
      ),
    if (canCopyLink)
      openOnSourceRow(l10n, sourceName: sourceName, open: actions.openLink),
  ];
  final removeGroup = <MenuItemSpec>[
    if (card.duration != null && inLibrary == true)
      MenuItemSpec(
        MenuItemId.library,
        icon: KIcons.removeFromLibrary,
        title: l10n.libraryMenuRemoveFromLibrary,
        action: MenuAction.run(actions.removeFromLibrary),
      ),
  ];
  final advanced = <List<MenuItemSpec>>[
    if (sourceGroup.isNotEmpty) sourceGroup,
    if (removeGroup.isNotEmpty) removeGroup,
  ];

  // Root groups: 2 Save (Add to library if not yet in library) · 3b Go to + Copy · 4 Advanced.
  final saveGroup = <MenuItemSpec>[
    if (card.duration != null && inLibrary != true)
      MenuItemSpec(
        MenuItemId.library,
        icon: KIcons.addToLibrary,
        title: l10n.libraryMenuAddToLibrary,
        enabled: inLibrary != null,
        action: inLibrary == null ? null : MenuAction.run(actions.addToLibrary),
      ),
  ];
  final goCopyGroup = <MenuItemSpec>[?goResult.row, ?copyResult.row];

  final bar = MenuActionBarSpec(
    kind: MenuBarKind.song,
    playNext: actions.playNext,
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
    playlistAction: MenuAction.runOver(actions.addToPlaylist),
    selectDisabledReason: l10n.libraryMenuBarNoSelect,
  );

  return MenuSpec(
    header: songMenuHeader(
      l10n,
      title: card.title,
      art: TrackArt.remote(onlineCardCoverRef(installId, card), seed: card.id),
      artist: artistText,
      remote: true,
      sourceName: sourceName,
      duration: card.duration,
      block: block,
    ),
    groups: withAdvanced(
      [saveGroup, goCopyGroup],
      advanced,
      l10n.libraryMenuAdvanced,
    ),
    advanced: advanced,
    pages: pages,
    actionBar: bar,
    favoriteClosesWhenOn: true,
    favoriteClosesWhenOff: inLibrary == false,
  );
}
