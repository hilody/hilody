import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/contract/online_card.dart';
import '../../state/search/online_play.dart' show OnlineListKey;
import '../rows/online_song_row.dart';

/// The rows of the loaded `tracks` of an album or artist page.
///
/// An album ([numbered]) draws rows with the plugin cover and the track number
/// as a badge on it, in the plugin's order, and tags a track with lyrics. An artist draws rows with covers and
/// appends "· N lượt nghe" to a row whose plugin gave a count. Only a track
/// plays on tap; [onPlay] gets the tapped card.
Widget detailTrackRows(
  BuildContext context,
  List<OnlineCard> cards, {
  required OnlineListKey listKey,
  required bool numbered,
  required void Function(OnlineCard card) onPlay,
}) => SliverPadding(
  padding: EdgeInsets.symmetric(horizontal: libraryRowGutter(context)),
  sliver: SliverFixedExtentList(
    itemExtent: KMediaCard.extentOf(
      MediaQuery.textScalerOf(context),
      hasLeading: true,
    ),
    delegate: SliverChildBuilderDelegate(
      (_, i) => OnlineSongRow(
        key: ValueKey(cards[i].id),
        card: cards[i],
        listKey: listKey,
        number: numbered ? i + 1 : null,
        showPlays: !numbered,
        onPlay: cards[i].kind == OnlineCardKind.track
            ? () => onPlay(cards[i])
            : null,
      ),
      childCount: cards.length,
    ),
  ),
);
