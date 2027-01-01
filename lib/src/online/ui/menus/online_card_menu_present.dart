import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart' show KMenuLoadFailed;

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/domain/membership/saved_items.dart' show SavedRef;
import '../../../library/ui/membership/saved_item_flows.dart';
import '../../../library/ui/menus/go_to_menu.dart';
import '../../../library/ui/menus/menu_action_runner.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../library/ui/menus/menu_page_presenter.dart';
import '../../../library/ui/menus/menu_renderer.dart';
import '../../domain/contract/online_capabilities.dart';
import '../../domain/contract/online_card.dart';
import '../../state/actions/online_copy_link.dart';
import '../../state/actions/online_library_state.dart'
    show readOnlineSavedStateOrUnsaved;
import '../../state/online_data_providers.dart';
import '../match/playable_ids.dart' show isViewOnlySource;
import '../rows/online_card_open.dart' show onlineCardHint;
import '../search/online_locations.dart';
import 'online_card_fetch.dart';
import 'online_card_menu.dart';
import 'online_menu_actions.dart';
import 'online_card_save.dart';
import 'online_song_menu.dart' show menuArtistsOf;
import 'online_source_name.dart';

/// Opens the menu of an album, playlist or artist card. Playing and queueing
/// fetch the page first; that run is cancelled when the page the menu was
/// opened on is popped. For a card whose plugin cannot open it, [hasPage] is
/// false: the menu has no play, shuffle, save or bar (they need the page
/// script).
Future<void> openOnlineCardMenu(
  BuildContext context, {
  required OnlineCard card,
  required String installId,
  bool hasPage = true,
  bool viaKeyboard = false,
}) {
  final cancel = cancelOnRoutePop(ModalRoute.of(context));
  return presentMenuPage(context, (container, root) async {
    final runner = MenuActionRunner(container, root);
    final l10n = AppLocalizations.of(root);
    final source = onlineSourceName(container, installId);
    // The menu offers library save and save-as-playlist for an album or
    // playlist only. (The top card's Thêm vào… can save an artist as a
    // playlist too: the long-press menu does not yet.)
    final savesAsPlaylist =
        hasPage &&
        (hasPage || !isViewOnlySource(container, installId)) &&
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
    final capabilities =
        container.read(onlineCapabilitiesProvider(installId)) ??
        const OnlineCapabilities();
    final ownArtistId = card.kind == OnlineCardKind.artist ? card.id : null;
    // The card's own page, then the artists on it.
    final goTo = <GoDestination>[
      if (hasPage)
        GoDestination(
          kind: switch (card.kind) {
            OnlineCardKind.artist => GoDestKind.artist,
            OnlineCardKind.playlist => GoDestKind.playlist,
            _ => GoDestKind.album,
          },
          name: card.title,
          // The playlist wording of the library menus is for local ones.
          directTitle: card.kind == OnlineCardKind.playlist
              ? l10n.playlistMenuGoTo
              : null,
          action: MenuAction.run((ctx) async {
            final location = switch (card.kind) {
              OnlineCardKind.artist => OnlineLocations.artist(
                installId,
                card.id,
              ),
              OnlineCardKind.playlist => OnlineLocations.playlist(
                installId,
                card.id,
              ),
              _ => OnlineLocations.album(installId, card.id),
            };
            unawaited(
              GoRouter.of(ctx)
                  .push<void>(location, extra: onlineCardHint(card)),
            );
          }),
        ),
      for (final a in menuArtistsOf(
        card,
        capabilities,
        ownArtistId: ownArtistId,
      ))
        GoDestination(
          kind: GoDestKind.artist,
          name: a.name,
          action: MenuAction.run((ctx) => acts.goArtist(ctx, a)),
        ),
    ];

    Future<List<OnlineCard>?> tracks({VoidCallback? onFailed}) =>
        loadDetailCardTracks(
          container,
          root,
          installId: installId,
          card: card,
          cancel: cancel,
          onFailed: onFailed,
        );
    Future<void> queueCard({required bool next}) async {
      final cards = await tracks();
      if (cards == null || !root.mounted) return;
      await acts.queue(root, runner, cards, next: next);
    }

    final spec = buildOnlineCardMenu(
      l10n: l10n,
      installId: installId,
      card: card,
      sourceName: source,
      canCopyLink: canCopy,
      hasPage: hasPage,
      saved: savedState.saved,
      goTo: goTo,
      actionBar: savesAsPlaylist
          ? onlineCollectionBar(
              playNext: () => unawaited(queueCard(next: true)),
              enqueue: () => unawaited(queueCard(next: false)),
              noFavoriteReason: l10n.onlineMenuBarNoFavoriteAll,
              playlistLoad: () async {
                var failed = false;
                final cards = await tracks(onFailed: () => failed = true);
                if (failed) throw const KMenuLoadFailed();
                if (cards == null) return null;
                return (ctx) => acts.addCardsToPlaylist(
                  ctx,
                  cards,
                  card.title,
                  stacked: true,
                );
              },
            )
          : null,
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
    return (renderMenu(spec, l10n, runner), runner);
  }, viaKeyboard: viaKeyboard);
}
