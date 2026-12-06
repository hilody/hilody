import 'package:flutter/widgets.dart' show BuildContext;
import 'package:kanaru_ui/kanaru_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/menus/menu_action_runner.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../library/ui/menus/menu_page_presenter.dart';
import '../../../library/ui/menus/menu_renderer.dart';
import '../../../media/domain/track_art.dart';
import '../../domain/contract/online_card.dart';
import '../../state/detail/detail_key.dart';
import '../../state/detail/detail_queue.dart';
import '../../state/detail/detail_state.dart';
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
  });

  final Future<void> Function(BuildContext context) queue;
  final Future<void> Function(BuildContext context) playNext;
  final Future<void> Function(BuildContext context) playlist;
  final Future<void> Function(BuildContext context) save;
}

/// The "Add to…" menu of an album or artist page as plain data: a tile
/// header named after the page, the queue rows, then the playlist rows.
MenuSpec buildOnlineAddToMenu({
  required AppLocalizations l10n,
  required String title,
  required OnlineAddToActions actions,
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
      MenuItemSpec(
        MenuItemId.playlist,
        icon: KIcons.playlistAdd,
        title: l10n.onlineAddToPlaylist,
        action: MenuAction.run(actions.playlist),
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

/// Opens "Add to…" for the page [loaded] shows: the cards are the ones its
/// play button plays, as loaded now. Nothing is written until a row is
/// chosen.
Future<void> openOnlineAddToMenu(
  BuildContext context, {
  required DetailKey detailKey,
  required DetailLoaded loaded,
  required String sourceName,
  bool viaKeyboard = false,
}) {
  final cards = detailPlayAll(detailKey, loaded);
  final installId = detailKey.browse.installId;
  final title = loaded.header.title;
  return presentMenuPage(context, (container, root) async {
    final runner = MenuActionRunner(container, root);
    final l10n = AppLocalizations.of(root);
    final acts = OnlineMenuActions(container, installId);
    final spec = buildOnlineAddToMenu(
      l10n: l10n,
      title: title,
      actions: OnlineAddToActions(
        queue: (ctx) => acts.queue(ctx, runner, cards, next: false),
        playNext: (ctx) => acts.queue(ctx, runner, cards, next: true),
        playlist: (ctx) => acts.addCardsToPlaylist(ctx, cards, title),
        save: (ctx) => saveAsNewPlaylist(
          container,
          ctx,
          SaveSnapshot(
            key: detailKey,
            title: title,
            sourceName: sourceName,
            // Paging follows the page's own rows; the sections come after.
            cards: detailRowQueue(loaded),
            tail: detailSectionTracks(detailKey, loaded),
            // The page's own tracks continue on the next page; an artist's
            // list sections do not, they are saved as they are.
            next: loaded.next,
            seenNext: loaded.seenNext,
            pages: loaded.pages,
            total: loaded.header.trackCount,
          ),
        ),
      ),
    );
    return (renderMenu(spec, l10n, runner), runner);
  }, viaKeyboard: viaKeyboard);
}

/// Opens "Add to…" for an album, playlist or artist [card] that is not
/// open: the same sheet as the page's, at once. The page is fetched when a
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
  return presentMenuPage(context, (container, root) async {
    final runner = MenuActionRunner(container, root);
    final l10n = AppLocalizations.of(root);
    final source = onlineSourceName(container, installId);
    final acts = OnlineMenuActions(container, installId);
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

    final spec = buildOnlineAddToMenu(
      l10n: l10n,
      title: card.title,
      actions: OnlineAddToActions(
        queue: (_) =>
            withCards((cards) => acts.queue(root, runner, cards, next: false)),
        playNext: (_) =>
            withCards((cards) => acts.queue(root, runner, cards, next: true)),
        playlist: (_) => withCards(
          (cards) => acts.addCardsToPlaylist(root, cards, card.title),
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
