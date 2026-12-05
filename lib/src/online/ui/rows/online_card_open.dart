import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/contract/card_reader.dart';
import '../../domain/contract/online_capabilities.dart';
import '../../domain/contract/online_card.dart';
import '../../state/online_data_providers.dart';
import '../menus/online_card_menu_present.dart';
import '../search/online_locations.dart';

/// The page an album or artist [card] of install [installId] opens, or null
/// when it opens none: another kind, a plugin that does not declare the
/// matching script, a plugin not known yet, or an id the plugin contract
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
    OnlineCardKind.artist when capabilities.artist => OnlineLocations.artist(
      installId,
      card.id,
    ),
    _ => null,
  };
}

/// Decides what a tap on an online card or row does and hands it to
/// [builder] as `onOpen`: opens the card's page, or null when the card opens
/// none (a track plays through its own callback; playlist cards do nothing).
/// The name of the card goes with the push so a page that cannot load can say
/// which album or artist it was. A card that opens a page also opens its menu
/// (long press, right click, menu key): the plugin declares the script the
/// menu's play needs.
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
      page == null ? null : () => context.push<void>(page, extra: card.title),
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
