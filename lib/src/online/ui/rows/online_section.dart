import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/contract/online_page.dart';
import '../../state/search/online_play.dart' show OnlineListKey;
import 'online_card_open.dart' show PlayCard;
import 'online_song_row.dart';
import 'online_top_result_card.dart';
import 'shelf_cards.dart';

export 'online_card_open.dart' show PlayCard;

/// The slivers of one section: `top` a card, `list` rows (at most
/// [maxListRows] when given), `shelf` a sideways shelf. Plain text titles, no
/// "see all" arrow. [listKey] names the list a played card belongs to.
/// [onPlay] plays a track of a `top` or `list` section with the page's queue;
/// a shelf plays its own tracks (see [shelfSlivers]). [showPlays] adds the play
/// count to a list row's third line when the plugin gave one (an artist's
/// top tracks).
List<Widget> onlineSectionSlivers(
  BuildContext context,
  PageSection section, {
  required OnlineListKey listKey,
  required PlayCard onPlay,
  int? maxListRows,
  bool showPlays = false,
}) {
  final l10n = AppLocalizations.of(context);
  final gutter = libraryGutter(context);
  switch (section.layout) {
    case SectionLayout.top:
      return [
        sectionTitleSliver(section.title ?? l10n.onlineTopResultTitle, gutter),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, KSpace.x4),
          sliver: SliverList.separated(
            itemCount: section.cards.length,
            separatorBuilder: (_, _) => const KGap(KSpace.x2),
            itemBuilder: (_, i) => OnlineTopResultCard(
              card: section.cards[i],
              listKey: listKey,
              onPlay: onPlay,
            ),
          ),
        ),
      ];
    case SectionLayout.list:
      final cards = maxListRows == null
          ? section.cards
          : section.cards.take(maxListRows).toList();
      return [
        if (section.title != null) sectionTitleSliver(section.title!, gutter),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: libraryRowGutter(context)),
          sliver: SliverFixedExtentList(
            itemExtent: KMediaCard.extentOf(MediaQuery.textScalerOf(context)),
            delegate: SliverChildBuilderDelegate(
              (_, i) => OnlineSongRow(
                key: ValueKey(cards[i].id),
                card: cards[i],
                listKey: listKey,
                rank: section.ranked ? i + 1 : null,
                showPlays: showPlays,
                // The row decides by kind: only a track plays.
                onPlay: () => onPlay(cards[i]),
              ),
              childCount: cards.length,
            ),
          ),
        ),
      ];
    case SectionLayout.shelf:
      return shelfSlivers(context, section, listKey: listKey);
  }
}

/// Title row of a section, shared with the lazy section's placeholders.
Widget sectionTitleSliver(String text, double gutter) => SliverPadding(
  padding: EdgeInsets.symmetric(horizontal: gutter),
  sliver: SliverToBoxAdapter(
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: KLayout.minTarget),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: Builder(
          builder: (context) => Semantics(
            header: true,
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    ),
  ),
);
