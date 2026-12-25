import 'package:flutter/widgets.dart' show BuildContext, Navigator;
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/membership/saved_item_flows.dart';
import '../../../library/ui/menus/menu_action_runner.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../library/ui/menus/menu_page_presenter.dart';
import '../../../library/ui/menus/menu_renderer.dart';
import '../../../library/ui/router_top_location.dart';
import '../../../media/domain/track_art.dart';
import '../../domain/contract/online_card.dart';
import '../../state/actions/online_library_state.dart'
    show readOnlineSavedStateOrUnsaved, savedArtistLine, savedItemKindOf;
import '../../state/detail/detail_key.dart';
import 'online_card_fetch.dart';
import 'online_card_save.dart';
import 'online_menu_actions.dart';
import 'online_menu_footer.dart' show onlineSourceName;
import 'online_save_flow.dart';

/// What the rows of the "Add to…" menu do once chosen.
class OnlineAddToActions {
  const OnlineAddToActions({
    required this.queue,
    required this.playNext,
    required this.playlist,
    required this.save,
    this.library,
  });

  final Future<void> Function(BuildContext context) queue;
  final Future<void> Function(BuildContext context) playNext;
  final Future<bool> Function(BuildContext context) playlist;
  final Future<void> Function(BuildContext context) save;

  /// Saves an album or playlist to the library or un-saves it; null for artist
  /// pages/cards.
  final Future<void> Function(BuildContext context)? library;
}

/// The "Add to…" menu of an album, playlist or artist card (the top result's
/// button) as plain data: a tile header named after the card, the queue rows, then Library (for albums
/// and playlists) and the playlist rows.
MenuSpec buildOnlineAddToMenu({
  required AppLocalizations l10n,
  required String title,
  required OnlineAddToActions actions,
  bool saved = false,
}) => MenuSpec(
  header: MenuHeader(
    image: MenuImage.tile,
    tileIcon: KIcons.playlistAdd,
    title: l10n.onlineAddTo,
    subtitle: title,
    art: TrackArt.local(coverKey: null, seed: title),
  ),
  groups: [
    [
      MenuItemSpec(
        MenuItemId.queueAppend,
        icon: KIcons.queueMusic,
        title: l10n.onlineAddToQueue,
        action: MenuAction.run(actions.queue),
      ),
      MenuItemSpec(
        MenuItemId.playNext,
        icon: KIcons.playlistPlay,
        title: l10n.libraryMenuPlayNext,
        action: MenuAction.run(actions.playNext),
      ),
    ],
    [
      if (actions.library != null)
        MenuItemSpec(
          MenuItemId.library,
          icon: saved ? KIcons.removeFromLibrary : KIcons.addToLibrary,
          title: l10n.onlineAddToLibrary,
          subtitle: saved ? l10n.onlineAddToLibrarySavedHint : null,
          action: MenuAction.run(actions.library!),
        ),
      MenuItemSpec(
        MenuItemId.playlist,
        icon: KIcons.playlistAdd,
        title: l10n.onlineAddToPlaylist,
        action: MenuAction.runOver(actions.playlist),
      ),
      MenuItemSpec(
        MenuItemId.playlistSaveAs,
        icon: KIcons.libraryAdd,
        title: l10n.onlineSaveAsNewPlaylist,
        subtitle: l10n.onlineSaveHint,
        action: MenuAction.run(actions.save),
      ),
    ],
  ],
);

/// Opens "Add to…" for an album, playlist or artist [card] that is not
/// open: the sheet, at once. The page is fetched when a
/// row is chosen (the run is cancelled when the page the sheet was opened on
/// is popped); a failed or empty fetch shows a toast. "Add to playlist"
/// opens its picker after that fetch.
Future<void> openOnlineCardAddToMenu(
  BuildContext context, {
  required OnlineCard card,
  required String installId,
  bool viaKeyboard = false,
}) {
  // Read before the sheet opens: after that the top route is the sheet.
  final route = pageRouteOf(context);
  final saveable = savedItemKindOf(card.kind) != null;
  return presentMenuPage(context, (container, root) async {
    final runner = MenuActionRunner(container, root);
    final l10n = AppLocalizations.of(root);
    final source = onlineSourceName(container, installId);
    final acts = OnlineMenuActions(container, installId);
    final savedState = saveable
        ? await readOnlineSavedStateOrUnsaved(
            container,
            installId,
            card.kind,
            card.id,
            timeout: menuLoadLimit,
          )
        : (ref: null, saved: false);
    final savedRef = savedState.ref;
    Future<void> withCards(
      Future<void> Function(List<OnlineCard> cards) use,
    ) async {
      final cards = await loadDetailCardTracks(
        container,
        root,
        installId: installId,
        card: card,
        cancel: cancelOnRoutePop(route),
      );
      if (cards == null || !root.mounted) return;
      await use(cards);
    }

    Future<bool> withCardsBool(
      Future<bool> Function(List<OnlineCard> cards) use,
    ) async {
      final menuRoute = topRouteOf(Navigator.of(root, rootNavigator: true));
      final cards = await loadDetailCardTracks(
        container,
        root,
        installId: installId,
        card: card,
        cancel: cancelOnRoutePop(route),
      );
      if (cards == null ||
          !root.mounted ||
          (menuRoute != null &&
              (!menuRoute.isActive || !menuRoute.isCurrent))) {
        return false;
      }
      return use(cards);
    }

    final spec = buildOnlineAddToMenu(
      l10n: l10n,
      title: card.title,
      saved: savedState.saved,
      actions: OnlineAddToActions(
        queue: (_) =>
            withCards((cards) => acts.queue(root, runner, cards, next: false)),
        playNext: (_) =>
            withCards((cards) => acts.queue(root, runner, cards, next: true)),
        library: saveable
            ? (ctx) => savedState.saved && savedRef != null
                  ? unsaveItemAndSay(
                      ctx,
                      savedRef,
                      name: card.title,
                      container: container,
                    )
                  : saveDetailCardToLibrary(
                      container,
                      ctx,
                      installId: installId,
                      card: card,
                      sourceName: source,
                      cancel: cancelOnRoutePop(route),
                    )
            : null,
        playlist: (_) => withCardsBool(
          (cards) =>
              acts.addCardsToPlaylist(root, cards, card.title, stacked: true),
        ),
        save: (ctx) => saveDetailCard(
          container,
          ctx,
          installId: installId,
          card: card,
          sourceName: source,
          cancel: cancelOnRoutePop(route),
        ),
      ),
    );
    return (renderMenu(spec, l10n, runner), runner);
  }, viaKeyboard: viaKeyboard);
}
