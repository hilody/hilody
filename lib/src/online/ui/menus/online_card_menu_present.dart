import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart'
    show ModalRoute, ScaffoldMessenger;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/menus/menu_action_runner.dart';
import '../../../library/ui/menus/menu_page_presenter.dart';
import '../../../library/ui/menus/menu_renderer.dart';
import '../../../plugins/data/run/run_cancel.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/failure/online_failure.dart';
import '../../state/actions/online_copy_link.dart';
import '../../state/actions/online_fetch_play.dart';
import '../../state/search/online_play.dart';
import 'online_card_menu.dart';
import 'online_menu_actions.dart';
import 'online_card_save.dart';
import 'online_menu_footer.dart';

/// Opens the menu of an album, playlist or artist card. Playing and queueing
/// fetch the page first; that run is cancelled when the page the menu was
/// opened on is popped. A card whose plugin cannot open it has no menu.
Future<void> openOnlineCardMenu(
  BuildContext context, {
  required OnlineCard card,
  required String installId,
  bool viaKeyboard = false,
}) {
  final cancel = RunCancel();
  // A page that is not a route of its own (a tab) never completes this.
  unawaited(ModalRoute.of(context)?.popped.then((_) => cancel.cancel()));
  return presentMenuPage(context, (container, root) async {
    final runner = MenuActionRunner(container, root);
    final l10n = AppLocalizations.of(root);
    final source = onlineSourceName(container, installId);
    final canCopy = await readLinkCopyable(
      container,
      installId,
      card.webUrl,
    ).timeout(menuLoadLimit);
    final acts = OnlineMenuActions(container, installId);
    // An album or playlist holds tracks to save; an artist does not.
    final savesAsPlaylist =
        card.kind == OnlineCardKind.album ||
        card.kind == OnlineCardKind.playlist;

    Future<void> play(BuildContext ctx, {required bool shuffle}) async {
      final failed = AppLocalizations.of(ctx).libraryPlayFailed;
      final messenger = ScaffoldMessenger.maybeOf(ctx);
      final result = await container
          .read(onlineFetchPlayProvider)
          .play(
            installId,
            source,
            card.kind,
            card.id,
            cancel: cancel,
            shuffle: shuffle,
          );
      if ((result == OnlinePlayResult.failed ||
              result == OnlinePlayResult.refused) &&
          messenger != null &&
          messenger.mounted) {
        showAppSnackBarOn(messenger, failed);
      }
    }

    final spec = buildOnlineCardMenu(
      l10n: l10n,
      installId: installId,
      card: card,
      sourceName: source,
      canCopyLink: canCopy,
      actions: OnlineCardMenuActions(
        play: (ctx) => play(ctx, shuffle: false),
        shuffle: (ctx) => play(ctx, shuffle: true),
        copyLink: (ctx) => acts.copyLink(ctx, card.webUrl!),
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
      final loaded = await container
          .read(onlineCardLoaderProvider)
          .load(installId, card.kind, card.id, cancel: cancel);
      if (!root.mounted || loaded is OnlineAbandoned) return;
      if (loaded is! OnlineOk<List<OnlineCard>> || loaded.value.isEmpty) {
        showAppSnackBar(root, l10n.libraryMenuQueueFailed);
        return;
      }
      await acts.queue(root, runner, loaded.value, next: next);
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
