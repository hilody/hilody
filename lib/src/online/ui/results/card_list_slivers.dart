import 'dart:math' as math;

import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../library/ui/collections/album_tile.dart'
    show albumCardMaxWidth, albumCardSpacing;
import '../../domain/contract/online_card.dart';
import '../../domain/results/result_kind.dart';
import '../../state/search/online_list_key.dart' show OnlineListKey;
import '../rows/online_card_open.dart' show PlayCard, onlineCardKey;
import '../rows/online_card_lines.dart' show onlineCardFooterExtent;
import '../rows/online_card_tile.dart';
import '../rows/online_card_row.dart';

/// The cards of one chip: a card grid ([grid]) or song rows. No title. A grid
/// of one [kind] ends with [waiting] grey cards of that kind while more load;
/// a screen reader hears one "Đang tải".
List<Widget> cardListSlivers(
  BuildContext context,
  List<OnlineCard> cards, {
  required bool grid,
  required OnlineListKey listKey,
  required PlayCard onPlay,
  ResultKind? kind,
  int waiting = 0,
}) {
  final scaler = MediaQuery.textScalerOf(context);
  if (grid) {
    final footer = math.max(
      onlineCardFooterExtent(scaler, cards),
      // The height must not change when the grey cards leave.
      KGridCard.footerExtent(scaler, filled: kind == ResultKind.albums),
    );
    return [
      SliverPadding(
        padding: const EdgeInsets.only(top: KSpace.x2),
        sliver: KCollectionGrid(
          itemCount: cards.length + waiting,
          maxTileWidth: albumCardMaxWidth,
          spacing: albumCardSpacing,
          footerExtent: footer,
          padding: EdgeInsets.symmetric(horizontal: libraryGutter(context)),
          itemBuilder: (_, i) {
            if (i >= cards.length) {
              final grey = KShelfSkeletonTile(
                kind: switch (kind) {
                  ResultKind.artists => KShelfSkeletonKind.artist,
                  ResultKind.playlists => KShelfSkeletonKind.playlist,
                  _ => KShelfSkeletonKind.album,
                },
              );
              if (i > cards.length) return grey;
              return Semantics(
                container: true,
                label: AppLocalizations.of(context).onlineLoading,
                child: grey,
              );
            }
            return OnlineCardTile(
              card: cards[i],
              listKey: listKey,
              onPlay: onPlay,
              cellFooterExtent: footer,
            );
          },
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
