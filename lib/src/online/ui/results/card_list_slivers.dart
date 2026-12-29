import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../library/ui/collections/album_tile.dart'
    show albumCardMaxWidth, albumCardSpacing;
import '../../domain/contract/online_card.dart';
import '../../state/search/online_list_key.dart' show OnlineListKey;
import '../rows/online_card_open.dart' show PlayCard, onlineCardKey;
import '../rows/online_card_lines.dart' show onlineCardFooterExtent;
import '../rows/online_card_tile.dart';
import '../rows/online_card_row.dart';

/// The cards of one chip: a card grid ([grid]) or song rows. No title.
List<Widget> cardListSlivers(
  BuildContext context,
  List<OnlineCard> cards, {
  required bool grid,
  required OnlineListKey listKey,
  required PlayCard onPlay,
}) {
  final scaler = MediaQuery.textScalerOf(context);
  if (grid) {
    final footer = onlineCardFooterExtent(scaler, cards);
    return [
      SliverPadding(
        padding: const EdgeInsets.only(top: KSpace.x2),
        sliver: KCollectionGrid(
          itemCount: cards.length,
          maxTileWidth: albumCardMaxWidth,
          spacing: albumCardSpacing,
          footerExtent: footer,
          padding: EdgeInsets.symmetric(horizontal: libraryGutter(context)),
          itemBuilder: (_, i) => OnlineCardTile(
            card: cards[i],
            listKey: listKey,
            onPlay: onPlay,
            cellFooterExtent: footer,
          ),
        ),
      ),
    ];
  }
  return [
    SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: libraryRowGutter(context)),
      sliver: SliverFixedExtentList(
        itemExtent: KMediaCard.extentOf(scaler),
        delegate: SliverChildBuilderDelegate(
          (_, i) => OnlineCardRow(
            key: onlineCardKey(cards[i]),
            card: cards[i],
            listKey: listKey,
            // The row decides by kind: only a track plays.
            onPlay: () => onPlay(cards[i]),
          ),
          childCount: cards.length,
        ),
      ),
    ),
  ];
}
