import 'package:flutter/widgets.dart' show BuildContext, VoidCallback;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/menus/copy_menu.dart';
import '../../../library/ui/menus/go_to_menu.dart';
import '../../../library/ui/menus/menu_layout.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../library/ui/menus/web_link_rows.dart';
import '../../../media/domain/track_art.dart';
import '../../domain/contract/online_card.dart';
import '../rows/online_card_cover.dart' show onlineCardCoverRef;
import '../rows/online_card_lines.dart' show onlineCardArtist;

/// What the rows of an album, playlist or artist card menu do once chosen.
/// The menu has closed by then.
class OnlineCardMenuActions {
  const OnlineCardMenuActions({
    required this.play,
    required this.shuffle,
    required this.copyLink,
    required this.openLink,
    this.library,
    this.save,
  });

  final Future<void> Function(BuildContext context) play;
  final Future<void> Function(BuildContext context) shuffle;
  final Future<void> Function(BuildContext context) copyLink;
  final Future<void> Function(BuildContext context) openLink;

  /// Saves the album or playlist to the library or un-saves it; null for
  /// artist cards or cards without a page.
  final Future<void> Function(BuildContext context)? library;

  /// Saves the album or playlist as a playlist; null for a card that cannot
  /// be.
  final Future<void> Function(BuildContext context)? save;
}

/// The menu of an album, playlist or artist card, as plain data. The third
/// line of the header is the source. A card without a page ([hasPage] false)
/// cannot be played or saved. Playing needs a fetch, so it happens after the
/// menu is chosen, never while it is built.
MenuSpec buildOnlineCardMenu({
  required AppLocalizations l10n,
  required String installId,
  required OnlineCard card,
  required String sourceName,
  required bool canCopyLink,
  required OnlineCardMenuActions actions,
  List<GoDestination> goTo = const [],
  MenuActionBarSpec? actionBar,
  bool hasPage = true,
  bool saved = false,
}) => onlineCollectionMenu(
  l10n,
  kind: hasPage && card.kind != OnlineCardKind.artist
      ? MenuKind.onlineCard
      : MenuKind.short,
  header: MenuHeader(
    image: switch (card.kind) {
      OnlineCardKind.artist => MenuImage.artist,
      OnlineCardKind.playlist => MenuImage.playlist,
      _ => MenuImage.album,
    },
    title: card.title,
    subtitle: onlineCardArtist(card),
    note: sourceName,
    art: TrackArt.remote(onlineCardCoverRef(installId, card), seed: card.id),
  ),
  first: [
    if (hasPage) ...[
      MenuItemSpec(
        MenuItemId.play,
        icon: KIcons.play,
        title: l10n.libraryPlay,
        action: MenuAction.run(actions.play),
      ),
      MenuItemSpec(
        MenuItemId.shuffle,
        icon: KIcons.shuffle,
        title: l10n.libraryShuffle,
        action: MenuAction.run(actions.shuffle),
      ),
    ],
  ],
  saved: saved,
  library: hasPage ? actions.library : null,
  save: hasPage ? actions.save : null,
  goTo: goTo,
  copy: onlineCollectionCopy(
    kind: card.kind,
    title: card.title,
    artist: card.artists.isNotEmpty
        ? card.artists.map((a) => a.name).join(', ')
        : card.artist,
    webLink: canCopyLink ? card.webUrl : null,
    sourceName: sourceName,
    copyLink: actions.copyLink,
  ),
  sourceName: sourceName,
  openLink: canCopyLink ? actions.openLink : null,
  actionBar: actionBar,
);

/// What "Copy" offers for an album, playlist or artist: an album with its
/// artist, the others their name; then the link, when there is one.
List<CopyField> onlineCollectionCopy({
  required OnlineCardKind kind,
  required String title,
  String? artist,
  String? webLink,
  String? sourceName,
  Future<void> Function(BuildContext context)? copyLink,
}) => [
  if (kind == OnlineCardKind.album)
    ...albumCopyFields(title: title, artist: artist)
  else
    CopyField(
      kind: kind == OnlineCardKind.artist
          ? CopyFieldKind.artistName
          : CopyFieldKind.playlistName,
      value: title,
    ),
  if (webLink != null)
    CopyField(
      kind: CopyFieldKind.link,
      value: webLink,
      sourceName: sourceName,
      customAction: copyLink == null ? null : MenuAction.run(copyLink),
    ),
];

/// The four slots of an album, playlist or artist menu. Its songs are not at
/// hand when it opens, so all of them cannot be liked from here.
MenuActionBarSpec onlineCollectionBar({
  required VoidCallback playNext,
  required VoidCallback enqueue,
  required String noFavoriteReason,
  MenuAction? playlistAction,
  Future<Future<bool> Function(BuildContext context)?> Function()? playlistLoad,
}) => MenuActionBarSpec(
  kind: MenuBarKind.collection,
  playNext: playNext,
  enqueue: enqueue,
  favoriteDisabledReason: noFavoriteReason,
  playlistAction: playlistAction,
  playlistLoad: playlistLoad,
);

/// The menu a card and a page's ⋮ share, each row only with its action:
/// [first]; library, [keep] and save as a playlist; radio; go to, copy and open
/// on the source. [kind] says which of them go to Advanced when more than five.
/// [asNewPlaylist] is the page's wording of the save row.
MenuSpec onlineCollectionMenu(
  AppLocalizations l10n, {
  required MenuKind kind,
  required MenuHeader header,
  List<MenuItemSpec> first = const [],
  bool saved = false,
  Future<void> Function(BuildContext context)? library,
  List<MenuItemSpec> keep = const [],
  Future<void> Function(BuildContext context)? save,
  bool asNewPlaylist = false,
  ({String subtitle, Future<void> Function(BuildContext context) run})? radio,
  List<GoDestination> goTo = const [],
  List<CopyField> copy = const [],
  String? sourceName,
  Future<void> Function(BuildContext context)? openLink,
  MenuActionBarSpec? actionBar,
}) {
  final goResult = buildGoToRow(l10n, goTo);
  final copyResult = buildCopyRow(l10n, copy);
  final groups = <List<MenuItemSpec>>[
    first,
    [
      if (library != null)
        MenuItemSpec(
          MenuItemId.library,
          icon: saved ? KIcons.removeFromLibrary : KIcons.addToLibrary,
          title: saved
              ? l10n.libraryMenuRemoveFromLibrary
              : l10n.libraryMenuAddToLibrary,
          action: MenuAction.run(library),
        ),
      ...keep,
      if (save != null)
        MenuItemSpec(
          MenuItemId.playlistSaveAs,
          icon: KIcons.libraryAdd,
          title: asNewPlaylist
              ? l10n.onlineSaveAsNewPlaylist
              : l10n.onlineSaveAsPlaylist,
          subtitle: l10n.onlineSaveHint,
          action: MenuAction.run(save),
        ),
    ],
    [
      if (radio != null)
        MenuItemSpec(
          MenuItemId.radio,
          icon: KIcons.startRadio,
          title: l10n.onlinePageRadio,
          subtitle: radio.subtitle,
          action: MenuAction.run(radio.run),
        ),
    ],
    [?goResult.row, ?copyResult.row],
    if (openLink != null)
      [openOnSourceRow(l10n, sourceName: sourceName!, open: openLink)],
  ];
  final spec = MenuSpec(
    header: header,
    groups: groups,
    pages: {
      if (goResult.page != null) goToPageKey: goResult.page!,
      if (copyResult.page != null) copyPageKey: copyResult.page!,
    },
    actionBar: actionBar,
  );
  return placeMenu(spec, kind);
}
