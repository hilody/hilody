import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../playback/state/playback_providers.dart';
// reuse-ok: ui-no-data: calls idProblem: no page for a bad card id
import '../../data/contract/card_reader.dart';
import '../../domain/contract/online_capabilities.dart';
import '../../domain/contract/online_card.dart';
import '../../state/actions/online_copy_link.dart' show copyableLinkProvider;
import '../../state/actions/online_track_resolve.dart';
import '../../state/match/match_states.dart';
import '../../state/online_data_providers.dart';
import '../../state/search/online_list_key.dart' show OnlineListKey;
import '../../state/search/online_play.dart' show playedIdsProvider;
import '../detail/detail_hint.dart';
import '../menus/online_card_menu_present.dart';
import '../menus/online_song_info_tap.dart';
import '../search/online_locations.dart';
import 'online_card_lines.dart' show onlineCardArtist;
import 'online_row_actions.dart';

/// Plays [card] (a track) with the queue the caller's list gave it.
typedef PlayCard = void Function(OnlineCard card);

/// Whether [card] is the song playing from the list [listKey]. Only a track
/// can be: ids are unique per kind, not across kinds.
bool watchOnlineCardPlaying(
  WidgetRef ref,
  OnlineListKey listKey,
  OnlineCard card,
) {
  if (card.kind != OnlineCardKind.track) return false;
  // A view-only source's song plays as another track, remembered for it.
  final matched = ref.watch(
    rowMatchProvider((installId: listKey.installId, itemId: card.id))
        .select((m) => m?.track),
  );
  final id =
      (matched?.value == -9 ? matched : null) ??
      ref.watch(playedIdsProvider(listKey).select((m) => m[card.id]));
  return id != null && ref.watch(isCurrentTrackProvider(id));
}

/// The widget key of [card] in a list that may mix kinds.
Key onlineCardKey(OnlineCard card) => ValueKey((card.kind, card.id));

/// The page an album, playlist or artist [card] of install [installId] opens,
/// or null when it opens none: another kind, a plugin that does not declare
/// the matching script, a plugin not known yet, or an id the plugin contract
/// refuses (it could not be handed back to the plugin).
String? onlineCardPage(
  OnlineCard card,
  String installId,
  OnlineCapabilities? capabilities,
) {
  if (capabilities == null || idProblem(card.id) != null) return null;
  return switch (card.kind) {
    OnlineCardKind.album when capabilities.album => OnlineLocations.album(
      installId,
      card.id,
    ),
    OnlineCardKind.playlist when capabilities.playlist =>
      OnlineLocations.playlist(installId, card.id),
    OnlineCardKind.artist when capabilities.artist => OnlineLocations.artist(
      installId,
      card.id,
    ),
    _ => null,
  };
}

/// What [card] tells the page it opens.
DetailHint onlineCardHint(OnlineCard card) =>
    DetailHint(title: card.title, owner: onlineCardArtist(card));

/// The one place that decides what a tap, a long press, a right click, the
/// menu key and the screen-reader menu action do on an online card, on every
/// layout (list row, shelf card, top result, grid) of every page. [builder]
/// draws the card and gets the tap and the menu opener.
///
/// - A track: tap = [onPlay] with [card] (the caller's queue; null = no tap);
///   the menu is the online song menu of [listKey].
/// - An album, playlist or artist whose plugin declares its script: tap =
///   its page, the menu = its card menu. The tapped card's name and owner go
///   with the push so a page that cannot load can say which one it was.
/// - Such a card with no page, but a link that may be copied: no tap, the menu
///   without what needs the page.
/// - Any other card: no tap and no menu.
class OnlineCardActions extends ConsumerWidget {
  const OnlineCardActions({
    super.key,
    required this.card,
    required this.listKey,
    required this.builder,
    this.onPlay,
    this.playNext,
  });

  final OnlineCard card;

  /// The list the card is on: names the install, and the artist whose page
  /// it is on (the song menu leaves that link out).
  final OnlineListKey listKey;
  final PlayCard? onPlay;
  final RemotePlayNext? playNext;

  /// [onMenu] opens the card's menu as the keyboard does (anchored to the
  /// card); null when the card has none.
  final Widget Function(
    BuildContext context,
    VoidCallback? onTap,
    VoidCallback? onMenu,
  )
  builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final installId = listKey.installId;
    final VoidCallback? onTap;
    final void Function({required bool viaKeyboard})? open;
    if (card.kind == OnlineCardKind.track) {
      final play = onPlay;
      onTap = play == null ? null : () => play(card);
      open = ({required viaKeyboard}) =>
          openSongMenuOf(context, card, listKey, viaKeyboard: viaKeyboard);
    } else {
      final capabilities = ref.watch(onlineCapabilitiesProvider(installId));
      final page = onlineCardPage(card, installId, capabilities);
      onTap = page == null
          ? null
          : () => context.push<void>(page, extra: onlineCardHint(card));
      final url = card.webUrl;
      // Watched only for a card without a page: the link is all it can offer.
      final linkOnly =
          capabilities != null &&
          page == null &&
          url != null &&
          (ref.watch(copyableLinkProvider((installId, url))).value ?? false);
      open = page == null && !linkOnly
          ? null
          : ({required viaKeyboard}) => unawaited(
              openOnlineCardMenu(
                context,
                card: card,
                installId: installId,
                hasPage: page != null,
                viaKeyboard: viaKeyboard,
              ),
            );
    }
    final opener = open;
    var child = builder(
      context,
      onTap,
      opener == null ? null : () => opener(viaKeyboard: true),
    );
    if (card.kind == OnlineCardKind.track) {
      child = remoteSongInfoShortcut(
        context,
        playNext: playNext,
        resolve: (container) => resolveOnlineTrack(container, installId, card),
        child: child,
      );
    }
    if (opener == null) return child;
    return KContextRegion(
      onOpen: (at) => opener(viaKeyboard: at == null),
      child: child,
    );
  }
}
