import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/contract/card_reader.dart';
import '../../domain/contract/online_capabilities.dart';
import '../../domain/contract/online_card.dart';
import '../../state/online_data_providers.dart';
import '../../state/search/online_list_key.dart' show OnlineListKey;
import '../detail/detail_hint.dart';
import '../menus/online_card_menu_present.dart';
import '../search/online_locations.dart';
import 'online_row_actions.dart';

/// Plays [card] (a track) with the queue the caller's list gave it.
typedef PlayCard = void Function(OnlineCard card);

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

/// The one place that decides what a tap, a long press, a right click and the
/// menu key do on an online card, on every layout (list row, shelf card, top
/// result, grid) of every page. [builder] draws the card and gets the tap.
///
/// - A track: tap = [onPlay] with [card] (the caller's queue; null = no tap);
///   the other gestures open the online song menu of [listKey].
/// - An album, playlist or artist whose plugin declares its script: tap =
///   its page, the other gestures = its card menu (see [OnlineCardOpen]).
/// - Any other card: no tap and no menu.
class OnlineCardActions extends ConsumerWidget {
  const OnlineCardActions({
    super.key,
    required this.card,
    required this.listKey,
    required this.builder,
    this.onPlay,
  });

  final OnlineCard card;

  /// The list the card is on: names the install, and the artist whose page
  /// it is on (the song menu leaves that link out).
  final OnlineListKey listKey;
  final PlayCard? onPlay;
  final Widget Function(BuildContext context, VoidCallback? onTap) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (card.kind != OnlineCardKind.track) {
      return OnlineCardOpen(
        card: card,
        installId: listKey.installId,
        builder: builder,
      );
    }
    final play = onPlay;
    return onlineSongMenuRegion(
      context,
      card,
      listKey,
      child: builder(context, play == null ? null : () => play(card)),
    );
  }
}

/// The page-and-menu half of [OnlineCardActions] for a card that is not a
/// track, handed to [builder] as `onOpen`: opens the card's page, or null
/// when it opens none. The tapped card's name and owner go with the push so a
/// page that cannot load can say which one it was. A card that opens a page
/// also opens its menu (long press, right click, menu key): the plugin
/// declares the script the menu's play needs.
///
/// Kept apart so a row that has its own track branch can still call it; new
/// code builds through [OnlineCardActions].
class OnlineCardOpen extends ConsumerWidget {
  const OnlineCardOpen({
    super.key,
    required this.card,
    required this.installId,
    required this.builder,
  });

  final OnlineCard card;
  final String installId;
  final Widget Function(BuildContext context, VoidCallback? onOpen) builder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final page = onlineCardPage(
      card,
      installId,
      ref.watch(onlineCapabilitiesProvider(installId)),
    );
    final child = builder(
      context,
      page == null
          ? null
          : () => context.push<void>(
              page,
              extra: DetailHint(title: card.title, owner: card.artist),
            ),
    );
    if (page == null) return child;
    return KContextRegion(
      onOpen: (at) => unawaited(
        openOnlineCardMenu(
          context,
          card: card,
          installId: installId,
          viaKeyboard: at == null,
        ),
      ),
      child: child,
    );
  }
}
