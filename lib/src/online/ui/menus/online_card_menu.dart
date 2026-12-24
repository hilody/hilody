import 'package:flutter/widgets.dart' show BuildContext;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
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
/// keeps the link row only. Playing needs a fetch, so it happens
/// after the menu is chosen, never while it is built.
MenuSpec buildOnlineCardMenu({
  required AppLocalizations l10n,
  required String installId,
  required OnlineCard card,
  required String sourceName,
  required bool canCopyLink,
  required OnlineCardMenuActions actions,
  bool hasPage = true,
  bool saved = false,
}) {
  final library = actions.library;
  final save = actions.save;
  return MenuSpec(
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
    groups: [
      if (hasPage)
        [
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
      if (hasPage && (library != null || save != null))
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
          if (save != null)
            MenuItemSpec(
              MenuItemId.playlistSaveAs,
              icon: KIcons.playlistAdd,
              title: l10n.onlineSaveAsPlaylist,
              subtitle: l10n.onlineSaveHint,
              action: MenuAction.run(save),
            ),
        ],
      if (canCopyLink)
        webLinkRows(
          l10n,
          sourceName: sourceName,
          copy: actions.copyLink,
          open: actions.openLink,
        ),
    ],
  );
}
