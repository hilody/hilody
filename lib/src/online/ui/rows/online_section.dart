import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../domain/contract/online_card.dart';
import '../../domain/contract/online_page.dart';
import '../../state/search/online_play.dart' show OnlineListKey;
import 'online_card_open.dart';
import 'online_card_tile.dart';
import 'online_song_row.dart';
import 'online_top_result_card.dart';

/// Starts playing [card] (a track) with the page's queue.
typedef PlayCard = void Function(OnlineCard card);

/// The slivers of one section: `top` a card, `list` rows (at most
/// [maxListRows] when given), `shelf` a sideways shelf. Plain text titles, no
/// "see all" arrow. [listKey] names the list a played row belongs to.
/// [showPlays] adds the play count to a list row's second line when the
/// plugin gave one (an artist's top tracks).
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
  VoidCallback? playOf(OnlineCard c) =>
      c.kind == OnlineCardKind.track ? () => onPlay(c) : null;
  switch (section.layout) {
    case SectionLayout.top:
      return [
        sectionTitleSliver(section.title ?? l10n.onlineTopResultTitle, gutter),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(gutter, 0, gutter, KSpace.x4),
          sliver: SliverList.separated(
            itemCount: section.cards.length,
            separatorBuilder: (_, _) => const KGap(KSpace.x2),
            itemBuilder: (_, i) => OnlineCardOpen(
              card: section.cards[i],
              installId: listKey.installId,
              builder: (_, onOpen) => OnlineTopResultCard(
                installId: listKey.installId,
                card: section.cards[i],
                onPlay: playOf(section.cards[i]),
                onOpen: onOpen,
              ),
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
                onPlay: playOf(cards[i]),
              ),
              childCount: cards.length,
            ),
          ),
        ),
      ];
    case SectionLayout.shelf:
      final desktop = FormFactor.of(context) == FormFactor.desktop;
      final width = desktop ? 150.0 : 128.0;
      final scaler = MediaQuery.textScalerOf(context);
      return [
        SliverPadding(
          padding: const EdgeInsets.only(bottom: KSpace.x3),
          sliver: SliverToBoxAdapter(
            child: KShelf(
              title: section.title ?? '',
              itemCount: section.cards.length,
              itemWidth: width,
              height: width + KGridCard.footerExtent(scaler),
              padding: EdgeInsets.symmetric(horizontal: gutter),
              scrollBackLabel: l10n.onlineShelfScrollBack,
              scrollForwardLabel: l10n.onlineShelfScrollForward,
              itemBuilder: (_, i) => OnlineCardTile(
                card: section.cards[i],
                installId: listKey.installId,
              ),
            ),
          ),
        ),
      ];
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
