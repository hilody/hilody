import 'dart:async';

import 'package:flutter/widgets.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/membership/saved_items.dart' show SavedRef;
import '../../../library/ui/membership/saved_item_flows.dart';
import '../../../library/ui/menus/menu_action_runner.dart';
import '../../../library/ui/menus/menu_page_presenter.dart';
import '../../../library/ui/menus/menu_renderer.dart';
// reuse-ok: ui-no-data: RunCancel, made here for the menu's plugin runs
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/contract/online_card.dart';
import '../../state/actions/online_copy_link.dart';
import '../../state/actions/online_library_state.dart'
    show readOnlineSavedStateOrUnsaved;
import 'online_card_fetch.dart';
import 'online_card_menu.dart';
import 'online_menu_actions.dart';
import 'online_card_save.dart';
import 'online_menu_footer.dart';

/// Opens the menu of an album, playlist or artist card. Playing and queueing
/// fetch the page first; that run is cancelled when the page the menu was
/// opened on is popped. A card whose plugin cannot open it has no menu in
/// lists; the top result card passes [hasPage] false and gets the menu with
/// "Sao chép liên kết" only (play, shuffle and save need the page script).
Future<void> openOnlineCardMenu(
  BuildContext context, {
  required OnlineCard card,
  required String installId,
  bool hasPage = true,
  bool viaKeyboard = false,
}) {
  final cancel = RunCancel();
  // A page that is not a route of its own (a tab) never completes this.
  unawaited(ModalRoute.of(context)?.popped.then((_) => cancel.cancel()));
  return presentMenuPage(context, (container, root) async {
    final runner = MenuActionRunner(container, root);
    final l10n = AppLocalizations.of(root);
    final source = onlineSourceName(container, installId);
    // The menu offers library save and save-as-playlist for an album or
    // playlist only. (The top card's Thêm vào… can save an artist as a
    // playlist too: the long-press menu does not yet.)
    final savesAsPlaylist =
        hasPage &&
        (card.kind == OnlineCardKind.album ||
            card.kind == OnlineCardKind.playlist);
    final (canCopy, savedState) = await (
      readLinkCopyable(
        container,
        installId,
        card.webUrl,
      ).timeout(menuLoadLimit),
      savesAsPlaylist
          ? readOnlineSavedStateOrUnsaved(
              container,
              installId,
              card.kind,
              card.id,
              timeout: menuLoadLimit,
            )
          : Future<({SavedRef? ref, bool saved})>.value((
              ref: null,
              saved: false,
            )),
    ).wait;
    final acts = OnlineMenuActions(container, installId);

    Future<void> play(BuildContext ctx, {required bool shuffle}) =>
        playDetailCard(
          container,
          ctx,
          installId: installId,
          sourceName: source,
          card: card,
          cancel: cancel,
          shuffle: shuffle,
        );

    final savedRef = savedState.ref;
    final spec = buildOnlineCardMenu(
      l10n: l10n,
      installId: installId,
      card: card,
      sourceName: source,
      canCopyLink: canCopy,
      hasPage: hasPage,
      saved: savedState.saved,
      actions: OnlineCardMenuActions(
        play: (ctx) => play(ctx, shuffle: false),
        shuffle: (ctx) => play(ctx, shuffle: true),
        copyLink: (ctx) => acts.copyLink(ctx, card.webUrl!),
        openLink: (ctx) => acts.openLink(ctx, card.webUrl!),
        library: savesAsPlaylist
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
                      cancel: cancel,
                    )
            : null,
        save: savesAsPlaylist
            ? (ctx) => saveDetailCard(
                container,
                ctx,
                installId: installId,
                card: card,
                sourceName: source,
                cancel: cancel,
              )
            : null,
      ),
    );
    Future<void> queueCard({required bool next}) async {
      final cards = await loadDetailCardTracks(
        container,
        root,
        installId: installId,
        card: card,
        cancel: cancel,
      );
      if (cards == null || !root.mounted) return;
      await acts.queue(root, runner, cards, next: next);
    }

    final page = renderMenu(spec, l10n, runner);
    return (
      savesAsPlaylist
          ? menuPageWithFooter(page, [
              onlineQueueButton(
                l10n,
                next: true,
                press: () {
                  unawaited(queueCard(next: true));
                },
              ),
              onlineQueueButton(
                l10n,
                next: false,
                press: () {
                  unawaited(queueCard(next: false));
                },
              ),
            ])
          : page,
      runner,
    );
  }, viaKeyboard: viaKeyboard);
}
