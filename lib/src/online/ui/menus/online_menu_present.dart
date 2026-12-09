import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/menus/menu_action_runner.dart';
import '../../../library/ui/menus/menu_page_presenter.dart';
import '../../../library/ui/menus/menu_renderer.dart';
import '../../domain/contract/online_capabilities.dart';
import '../../domain/contract/online_card.dart';
import '../../state/actions/online_copy_link.dart';
import '../../state/actions/online_favorite_locators_provider.dart';
import '../../state/online_data_providers.dart';
import 'online_menu_actions.dart';
import 'online_menu_footer.dart';
import 'online_song_info_tap.dart';
import 'online_song_menu.dart';

/// Opens the menu of an online song. [ownArtistId] is the artist page the
/// row is on, so the menu never links back to it. Opening and closing the
/// menu writes nothing; a row's action writes what it needs.
Future<void> openOnlineSongMenu(
  BuildContext context, {
  required OnlineCard card,
  required String installId,
  String? ownArtistId,
  bool viaKeyboard = false,
}) {
  // A radio started here ends with the page the menu was opened on.
  final page = pageRouteOf(context);
  return presentMenuPage(context, (container, root) async {
    final runner = MenuActionRunner(container, root);
    final l10n = AppLocalizations.of(root);
    final source = onlineSourceName(container, installId);
    final capabilities =
        container.read(onlineCapabilitiesProvider(installId)) ??
        const OnlineCapabilities();
    final favorite =
        container
            .read(onlineFavoriteLocatorsProvider(installId))
            .value
            ?.contains(card.id) ??
        false;
    final canCopy = await readLinkCopyable(
      container,
      installId,
      card.webUrl,
    ).timeout(menuLoadLimit);
    final artist = menuArtistOf(card, capabilities, ownArtistId: ownArtistId);
    final acts = OnlineMenuActions(container, installId);
    final spec = buildOnlineSongMenu(
      l10n: l10n,
      installId: installId,
      card: card,
      sourceName: source,
      favorite: favorite,
      artist: artist,
      canCopyLink: canCopy,
      actions: OnlineSongMenuActions(
        setFavorite: (ctx, {required on}) =>
            acts.setFavorite(ctx, card, on: on),
        addToPlaylist: (ctx) => acts.addToPlaylist(ctx, card),
        goArtist: (ctx) => acts.goArtist(ctx, artist!),
        copyLink: (ctx) => acts.copyLink(ctx, card.webUrl!),
        openLink: (ctx) => acts.openLink(ctx, card.webUrl!),
        // A live station (no duration) has no songs like it.
        radio: capabilities.related && card.duration != null
            ? (ctx) =>
                  acts.radio(ctx, card, source, cancel: cancelOnRoutePop(page))
            : null,
      ),
    );
    // One per menu, so its guard covers every tap on this menu's header.
    final infoTap = OnlineSongInfoTap(container, installId, card);
    return (
      menuPageWithFooter(
        renderMenu(
          spec,
          l10n,
          runner,
          onHeaderTap: (viaKeyboard) => unawaited(infoTap(root, viaKeyboard)),
        ),
        [
          onlineQueueButton(
            l10n,
            next: true,
            press: () {
              unawaited(acts.queue(root, runner, [card], next: true));
            },
          ),
          onlineQueueButton(
            l10n,
            next: false,
            press: () {
              unawaited(acts.queue(root, runner, [card], next: false));
            },
          ),
        ],
      ),
      runner,
    );
  }, viaKeyboard: viaKeyboard);
}
