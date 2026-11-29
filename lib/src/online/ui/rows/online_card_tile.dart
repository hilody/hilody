import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../domain/contract/online_card.dart';

/// A card of a `shelf` section: placeholder cover, title, artist or
/// subtitle. It does nothing on tap (pages for albums, playlists and artists
/// come later); artists are round.
class OnlineCardTile extends StatelessWidget {
  const OnlineCardTile({super.key, required this.card});

  final OnlineCard card;

  @override
  Widget build(BuildContext context) {
    final round = card.kind == OnlineCardKind.artist;
    return KGridCard(
      circle: round,
      title: card.title,
      subtitle: card.artist ?? card.subtitle,
      coverBuilder: (context, side) => KCover(
        image: null,
        size: side,
        placeholderSeed: card.id,
        circle: round,
      ),
    );
  }
}
