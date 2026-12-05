import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/contract/online_card.dart';
import 'online_card_cover.dart';
import 'online_card_open.dart';

/// A card of a `shelf` section or a grid: placeholder cover, title and artist
/// (a blank line when it has none, so the cards keep one height). An album or
/// artist card of a plugin that declares the matching page opens it on tap;
/// other cards do nothing. Artists are round.
class OnlineCardTile extends StatelessWidget {
  const OnlineCardTile({
    super.key,
    required this.card,
    required this.installId,
  });

  final OnlineCard card;
  final String installId;

  @override
  Widget build(BuildContext context) {
    final round = card.kind == OnlineCardKind.artist;
    return OnlineCardOpen(
      card: card,
      installId: installId,
      builder: (context, onOpen) => KGridCard(
        circle: round,
        title: card.title,
        subtitle: card.artist,
        onTap: onOpen,
        coverBuilder: (context, side) =>
            OnlineCardCover(installId: installId, card: card, dimension: side),
      ),
    );
  }
}
