import 'package:flutter/widgets.dart' show BuildContext;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../library/ui/menus/song_menu_header.dart';
import '../../../library/ui/menus/web_link_rows.dart';
import '../../../media/domain/track_art.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_capabilities.dart';
import '../rows/online_card_cover.dart' show onlineCardCoverRef;

/// What the rows of an online song menu do once chosen. The menu has closed
/// by then; each gets the root navigator's context.
class OnlineSongMenuActions {
  const OnlineSongMenuActions({
    required this.setFavorite,
    required this.addToPlaylist,
    required this.addToLibrary,
    required this.removeFromLibrary,
    required this.goArtist,
    required this.copyLink,
    required this.openLink,
    this.radio,
  });

  /// Adds the song to Favorites or takes it out.
  final Future<void> Function(BuildContext context, {required bool on})
  setFavorite;
  final Future<void> Function(BuildContext context) addToPlaylist;
  final Future<void> Function(BuildContext context) addToLibrary;
  final Future<void> Function(BuildContext context) removeFromLibrary;
  final Future<void> Function(BuildContext context) goArtist;
  final Future<void> Function(BuildContext context) copyLink;
  final Future<void> Function(BuildContext context) openLink;

  /// Starts a radio from the song; null when the plugin has no `related`.
  final Future<void> Function(BuildContext context)? radio;
}

/// The artist the "go to artist" row opens: the first with a plugin id that
/// is not [ownArtistId] (the artist page the song is listed on). Null when
/// there is none or the plugin has no artist page.
CardRef? menuArtistOf(
  OnlineCard card,
  OnlineCapabilities capabilities, {
  String? ownArtistId,
}) {
  if (!capabilities.artist) return null;
  for (final a in card.artists) {
    if (a.id == null || a.id == ownArtistId) continue;
    return a;
  }
  return null;
}

/// The menu of an online song, as plain data: no row is written by building
/// it, each row's action writes only what it needs. No "Ask AI", no
/// download.
MenuSpec buildOnlineSongMenu({
  required AppLocalizations l10n,
  required String installId,
  required OnlineCard card,
  required String sourceName,
  required bool? favorite,
  required bool? inLibrary,
  required CardRef? artist,
  required bool canCopyLink,
  required OnlineSongMenuActions actions,
}) {
  final radio = actions.radio;
  return MenuSpec(
    header: songMenuHeader(
      l10n,
      title: card.title,
      art: TrackArt.remote(onlineCardCoverRef(installId, card), seed: card.id),
      artist: card.artist,
      remote: true,
      sourceName: sourceName,
      duration: card.duration,
    ),
    groups: [
      [
        MenuItemSpec(
          MenuItemId.favorite,
          icon: favorite == true ? KIcons.heartFilled : KIcons.heart,
          title: favorite == true
              ? l10n.libraryFavoriteRemove
              : l10n.libraryFavoriteAdd,
          enabled: favorite != null,
          action: favorite == null
              ? null
              : MenuAction.run(
                  (context) => actions.setFavorite(context, on: !favorite),
                ),
        ),
        MenuItemSpec(
          MenuItemId.playlist,
          icon: KIcons.playlistAdd,
          title: l10n.libraryMenuAddToPlaylist,
          action: MenuAction.run(actions.addToPlaylist),
        ),
        if (card.duration != null)
          MenuItemSpec(
            MenuItemId.library,
            icon: inLibrary == true
                ? KIcons.removeFromLibrary
                : KIcons.addToLibrary,
            title: inLibrary == true
                ? l10n.libraryMenuRemoveFromLibrary
                : l10n.libraryMenuAddToLibrary,
            enabled: inLibrary != null,
            action: inLibrary == null
                ? null
                : MenuAction.run(
                    inLibrary
                        ? actions.removeFromLibrary
                        : actions.addToLibrary,
                  ),
          ),
      ],
      if (artist != null || radio != null)
        [
          if (artist != null)
            MenuItemSpec(
              MenuItemId.goArtist,
              icon: KIcons.artists,
              title: l10n.onlineGoToArtist(artist.name),
              action: MenuAction.run(actions.goArtist),
            ),
          if (radio != null)
            MenuItemSpec(
              MenuItemId.radio,
              icon: KIcons.trend,
              title: l10n.onlineStartRadio,
              subtitle: l10n.onlineStartRadioHint(sourceName),
              action: MenuAction.run(radio),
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
