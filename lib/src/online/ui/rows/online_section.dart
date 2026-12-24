import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/contract/online_page.dart';
import '../../state/see_all/see_all_section.dart' show sectionHasSeeAll;
import '../../state/search/online_play.dart' show OnlineListKey, OnlinePlayPage;
import 'online_card_open.dart' show PlayCard, onlineCardKey;
import 'online_card_row.dart';
import 'online_top_result_card.dart';
import 'section_see_all_title.dart';
import 'shelf_cards.dart';

export 'online_card_open.dart' show PlayCard;

/// The slivers of one section: `top` a card, `list` rows (at most
/// [maxListRows] when given), `shelf` a sideways shelf. A non-null [onSeeAll]
/// draws a `›` (and makes the title open it) on every section that has a Xem
/// tất cả page ([sectionHasSeeAll]): a titled shelf, a titled `list` with a
/// plugin `more` script, or a titled `list` cut to [maxListRows]. Null: none.
/// [seeAllOnly] names that `›` when it selects a chip ("Chỉ bài hát").
/// [listKey] names the list a played card belongs to. [page] is the album,
/// playlist or artist page the section is on (null: none); a tapped shelf song
/// is named after it.
/// [onPlay] plays a track of a `top` or `list` section with the page's queue;
/// a shelf plays its own tracks (see [shelfSlivers]). [showPlays] adds the play
/// count to a list row's third line when the plugin gave one (an artist's
/// top tracks).
List<Widget> onlineSectionSlivers(
  BuildContext context,
  PageSection section, {
  required OnlineListKey listKey,
  required OnlinePlayPage? page,
  required PlayCard onPlay,
  int? maxListRows,
  VoidCallback? onSeeAll,
  String? seeAllOnly,
  bool showPlays = false,
}) {
  final l10n = AppLocalizations.of(context);
  final gutter = libraryGutter(context);
  final seeAll =
      onSeeAll != null &&
          sectionHasSeeAll(
            layout: section.layout,
            title: section.title,
            cards: section.cards.length,
            maxListRows: maxListRows,
            more: section.moreCall != null,
          )
      ? onSeeAll
      : null;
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
        if (section.title != null)
          sectionTitleSliver(
            section.title!,
            gutter,
            onSeeAll: seeAll,
            onlyLabel: seeAllOnly,
          ),
        SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: libraryRowGutter(context)),
          sliver: SliverFixedExtentList(
            itemExtent: KMediaCard.extentOf(MediaQuery.textScalerOf(context)),
            delegate: SliverChildBuilderDelegate(
              (_, i) => OnlineCardRow(
                key: onlineCardKey(cards[i]),
                card: cards[i],
                listKey: listKey,
                rank: section.ranked ? i + 1 : null,
                positionMax: section.ranked ? cards.length : null,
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
      return shelfSlivers(
        context,
        section,
        listKey: listKey,
        page: page,
        onSeeAll: seeAll,
        onlyLabel: seeAllOnly,
      );
  }
}

/// Title row of a section, shared with the lazy section's placeholders.
/// With [onSeeAll] the title opens the section's Xem tất cả page and a `›`
/// button sits at its end; [onlyLabel] names it when it selects a chip.
Widget sectionTitleSliver(
  String text,
  double gutter, {
  VoidCallback? onSeeAll,
  String? onlyLabel,
}) => SliverPadding(
  padding: EdgeInsets.symmetric(horizontal: gutter),
  sliver: SliverToBoxAdapter(
    child: onSeeAll == null
        ? SectionTitleText(text)
        : SectionSeeAllTitle(
            text: text,
            onSeeAll: onSeeAll,
            onlyLabel: onlyLabel,
          ),
  ),
);
