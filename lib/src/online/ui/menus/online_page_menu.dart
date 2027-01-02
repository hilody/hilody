import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:hilody_ui/hilody_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/membership/saved_item_flows.dart';
import '../../../library/ui/menus/copy_menu.dart';
import '../../../library/ui/menus/go_to_menu.dart';
import '../../../library/ui/menus/menu_action_runner.dart';
import '../../../library/ui/menus/menu_layout.dart';
import '../../../library/ui/menus/menu_model.dart';
import '../../../library/ui/menus/menu_page_presenter.dart';
import '../../../library/ui/menus/menu_renderer.dart';
import '../../../media/domain/track_art.dart';
import '../../domain/contract/online_capabilities.dart';
import '../../domain/contract/online_card.dart';
import '../../state/actions/online_copy_link.dart';
import '../../state/actions/online_library_state.dart'
    show readOnlineSavedStateOrUnsaved, savedArtistLine, savedItemKindOf;
import '../../state/detail/detail_key.dart';
import '../../state/detail/detail_queue.dart';
import '../../state/detail/detail_state.dart';
import '../../state/online_data_providers.dart';
import '../match/playable_ids.dart' show isViewOnlySource;
import '../rows/online_card_cover.dart' show onlineItemCoverRef;
import 'online_card_menu.dart';
import 'online_menu_actions.dart';
import 'online_save_flow.dart';
import 'online_song_menu.dart' show menuArtistRefs;

/// The ⋮ of an album, playlist or artist page as plain data. [play] and
/// [shuffle] do what the buttons beside it do; [play] is null on a page with no
/// Play button. Without [hasSongs] both are dimmed.
MenuSpec buildOnlinePageMenu(
  AppLocalizations l10n, {
  required MenuKind kind,
  required MenuHeader header,
  required String sourceName,
  required bool saved,
  required VoidCallback shuffle,
  VoidCallback? play,
  bool hasSongs = true,
  Future<void> Function(BuildContext context)? library,
  List<MenuItemSpec> keep = const [],
  Future<void> Function(BuildContext context)? save,
  ({String subtitle, Future<void> Function(BuildContext context) run})? radio,
  List<GoDestination> goTo = const [],
  List<CopyField> copy = const [],
  Future<void> Function(BuildContext context)? openLink,
  MenuActionBarSpec? actionBar,
}) => onlineCollectionMenu(
  l10n,
  kind: kind,
  header: header,
  first: [
    for (final (id, icon, title, run) in [
      if (play != null) (MenuItemId.play, KIcons.play, l10n.libraryPlay, play),
      (MenuItemId.shuffle, KIcons.shuffle, l10n.libraryShuffle, shuffle),
    ])
      MenuItemSpec(
        id,
        icon: icon,
        title: title,
        subtitle: hasSongs ? null : l10n.libraryNothingToPlay,
        enabled: hasSongs,
        action: MenuAction.run((_) async => run()),
      ),
  ],
  saved: saved,
  library: library,
  keep: keep,
  save: save,
  asNewPlaylist: true,
  radio: radio,
  goTo: goTo,
  copy: copy,
  sourceName: sourceName,
  openLink: openLink,
  actionBar: actionBar,
);

/// Opens the ⋮ of the page [loaded] shows: the cards are the ones its play
/// button plays, as loaded now. Nothing is written until a row is chosen.
/// [onRadio] is null when the source has no `related` or nothing can seed it.
Future<void> openOnlinePageMenu(
  BuildContext context, {
  required DetailKey detailKey,
  required DetailLoaded loaded,
  required String sourceName,
  required VoidCallback onShuffle,
  VoidCallback? onPlay,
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
    // A view-only source's songs cannot be saved or queued as a list.
    final keeps = has && !isViewOnlySource(container, installId);
    // The page is already open: only its artists are somewhere else to go.
    final artists = menuArtistRefs(
      head.artists,
      container.read(onlineCapabilitiesProvider(installId)) ??
          const OnlineCapabilities(),
      ownArtistId: kind == OnlineCardKind.artist ? detailKey.id : null,
    );
    Future<void> queue({required bool next}) =>
        acts.queue(root, runner, cards, next: next);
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
      kind: MenuKind.onlinePage,
      play: onPlay,
      shuffle: onShuffle,
      hasSongs: has,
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
      library: saveable && (keeps || savedState.saved)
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
      save: keeps ? (ctx) => saveAsNewPlaylist(container, ctx, snapshot) : null,
      radio: onRadio == null
          ? null
          : (
              subtitle: l10n.onlinePageRadioHint(title, sourceName),
              run: (_) async => onRadio(),
            ),
      goTo: [
        for (final a in artists)
          GoDestination(
            kind: GoDestKind.artist,
            name: a.name,
            action: MenuAction.run((ctx) => acts.goArtist(ctx, a)),
          ),
      ],
      copy: onlineCollectionCopy(
        kind: kind,
        title: title,
        artist: head.artists.isNotEmpty
            ? head.artists.map((a) => a.name).join(', ')
            : line,
        webLink: canCopy ? webUrl : null,
        sourceName: sourceName,
        copyLink: canCopy ? (ctx) => acts.copyLink(ctx, webUrl!) : null,
      ),
      openLink: canCopy ? (ctx) => acts.openLink(ctx, webUrl!) : null,
      actionBar: keeps
          ? onlineCollectionBar(
              playNext: () => unawaited(queue(next: true)),
              enqueue: () => unawaited(queue(next: false)),
              noFavoriteReason: l10n.onlinePageBarNoFavoriteAll,
              playlistAction: MenuAction.runOver(
                (ctx) =>
                    acts.addCardsToPlaylist(ctx, cards, title, stacked: true),
              ),
            )
          : null,
    );
    return (renderMenu(spec, l10n, runner), runner);
  }, viaKeyboard: viaKeyboard);
}
