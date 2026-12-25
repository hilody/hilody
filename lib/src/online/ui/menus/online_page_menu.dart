import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/membership/saved_item_flows.dart';
import '../../../library/ui/menus/menu_action_runner.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../library/ui/menus/menu_page_presenter.dart';
import '../../../library/ui/menus/menu_renderer.dart';
import '../../../media/domain/track_art.dart';
import '../../domain/contract/online_card.dart';
import '../../state/actions/online_copy_link.dart';
import '../../state/actions/online_library_state.dart'
    show readOnlineSavedStateOrUnsaved, savedArtistLine, savedItemKindOf;
import '../../state/detail/detail_key.dart';
import '../../state/detail/detail_queue.dart';
import '../../state/detail/detail_state.dart';
import '../rows/online_card_cover.dart' show onlineItemCoverRef;
import 'online_card_menu.dart';
import 'online_menu_actions.dart';
import 'online_menu_footer.dart';
import 'online_save_flow.dart';

/// The ⋮ of an album, playlist or artist page as plain data. Play and shuffle
/// are not here: they are the buttons beside it.
MenuSpec buildOnlinePageMenu(
  AppLocalizations l10n, {
  required MenuHeader header,
  required String sourceName,
  required bool saved,
  Future<void> Function(BuildContext context)? library,
  Future<bool> Function(BuildContext context)? playlist,
  Future<void> Function(BuildContext context)? save,
  ({String subtitle, Future<void> Function(BuildContext context) run})? radio,
  Future<void> Function(BuildContext context)? copyLink,
  Future<void> Function(BuildContext context)? openLink,
}) => MenuSpec(
  header: header,
  groups: onlineCollectionGroups(
    l10n,
    sourceName: sourceName,
    saved: saved,
    library: library,
    playlist: playlist,
    save: save,
    asNewPlaylist: true,
    radio: radio,
    copyLink: copyLink,
    openLink: openLink,
  ),
);

/// The footer of a page's ⋮: play next and add to the queue.
List<KMenuButton> onlinePageFooter(
  AppLocalizations l10n,
  Future<void> Function({required bool next}) queue,
) => [
  for (final next in [true, false])
    onlineQueueButton(
      l10n,
      next: next,
      press: () => unawaited(queue(next: next)),
    ),
];

/// Opens the ⋮ of the page [loaded] shows: the cards are the ones its play
/// button plays, as loaded now. Nothing is written until a row is chosen.
/// [onRadio] is null when the source has no `related` or nothing can seed it.
Future<void> openOnlinePageMenu(
  BuildContext context, {
  required DetailKey detailKey,
  required DetailLoaded loaded,
  required String sourceName,
  String? ownerHint,
  VoidCallback? onRadio,
  bool viaKeyboard = false,
}) {
  final cards = detailPlayAll(detailKey, loaded);
  final installId = detailKey.browse.installId;
  final head = loaded.header;
  final title = head.title;
  final webUrl = head.webUrl;
  final kind = detailKey.kind;
  final saveable = savedItemKindOf(kind) != null;
  final line = kind == OnlineCardKind.artist
      ? (head.subtitle ?? '')
      : savedArtistLine(
          kind,
          artists: head.artists,
          subtitle: head.subtitle,
          fallback: ownerHint,
        );
  return presentMenuPage(context, (container, root) async {
    final runner = MenuActionRunner(container, root);
    final l10n = AppLocalizations.of(root);
    final acts = OnlineMenuActions(container, installId);
    final (canCopy, savedState) = await (
      readLinkCopyable(container, installId, webUrl).timeout(menuLoadLimit),
      saveable
          ? readOnlineSavedStateOrUnsaved(
              container,
              installId,
              kind,
              detailKey.id,
              timeout: menuLoadLimit,
            )
          : Future.value((ref: null, saved: false)),
    ).wait;
    final savedRef = savedState.ref;
    final has = cards.isNotEmpty;
    final snapshot = SaveSnapshot(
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
      total: head.trackCount,
    );
    final spec = buildOnlinePageMenu(
      l10n,
      header: MenuHeader(
        image: switch (kind) {
          OnlineCardKind.artist => MenuImage.artist,
          OnlineCardKind.playlist => MenuImage.playlist,
          _ => MenuImage.album,
        },
        title: title,
        subtitle: line.trim().isEmpty ? null : line,
        note: sourceName,
        art: TrackArt.remote(
          onlineItemCoverRef(installId, kind, detailKey.id, head.artworkUrl),
          seed: detailKey.id,
        ),
      ),
      sourceName: sourceName,
      saved: savedState.saved,
      library: saveable && (has || savedState.saved)
          ? (ctx) => savedState.saved && savedRef != null
                ? unsaveItemAndSay(
                    ctx,
                    savedRef,
                    name: title,
                    container: container,
                  )
                : saveToLibrary(
                    container,
                    ctx,
                    snapshot,
                    artistLine: line,
                    year: head.year,
                    alreadyCapped: loaded.capped,
                  )
          : null,
      playlist: has
          ? (ctx) => acts.addCardsToPlaylist(ctx, cards, title, stacked: true)
          : null,
      save: has ? (ctx) => saveAsNewPlaylist(container, ctx, snapshot) : null,
      radio: onRadio == null
          ? null
          : (
              subtitle: l10n.onlinePageRadioHint(title, sourceName),
              run: (_) async => onRadio(),
            ),
      copyLink: canCopy ? (ctx) => acts.copyLink(ctx, webUrl!) : null,
      openLink: canCopy ? (ctx) => acts.openLink(ctx, webUrl!) : null,
    );
    final page = renderMenu(spec, l10n, runner);
    return (
      has
          ? menuPageWithFooter(
              page,
              onlinePageFooter(
                l10n,
                ({required next}) =>
                    acts.queue(root, runner, cards, next: next),
              ),
            )
          : page,
      runner,
    );
  }, viaKeyboard: viaKeyboard);
}
