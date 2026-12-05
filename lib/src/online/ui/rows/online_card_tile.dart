import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/contract/online_card.dart';
import '../../state/search/online_list_key.dart' show OnlineListKey;
import 'online_card_cover.dart';
import 'online_card_open.dart';

/// A card of a `shelf` section or a grid: cover, title and artist (a blank
/// line when it has none, so the cards keep one height). What a tap and a long
/// press do is [OnlineCardActions]' rule: a track plays through [onPlay] and
/// opens the song menu; an album, playlist or artist of a plugin that declares
/// the page opens it and its card menu; other cards do nothing. Artists are
/// round.
class OnlineCardTile extends StatelessWidget {
  const OnlineCardTile({
    super.key,
    required this.card,
    required this.listKey,
    this.onPlay,
  });

  final OnlineCard card;
  final OnlineListKey listKey;

  /// Plays a track card with the queue of the shelf or grid it is in.
  final PlayCard? onPlay;

  @override
  Widget build(BuildContext context) {
    final round = card.kind == OnlineCardKind.artist;
    return OnlineCardActions(
      card: card,
      listKey: listKey,
      onPlay: onPlay,
      builder: (context, onTap) => KGridCard(
        circle: round,
        title: card.title,
        subtitle: card.artist,
        onTap: onTap,
        coverBuilder: (context, side) => OnlineCardCover(
          installId: listKey.installId,
          card: card,
          dimension: side,
        ),
      ),
    );
  }
}
