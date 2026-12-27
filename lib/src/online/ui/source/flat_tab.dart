import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../library/ui/collections/album_tile.dart'
    show albumCardMaxWidth, albumCardSpacing;
import '../../domain/contract/online_card.dart';
import '../../state/browse/browse_queue.dart';
import '../../state/browse/tab_state.dart';
import '../../state/search/online_search_state.dart'
    show PagingFailed, PagingLoading;
import '../../state/search/online_play.dart' show OnlineListKey;
import '../rows/online_card_lines.dart' show onlineCardFooterExtent;
import '../rows/online_card_open.dart' show onlineCardKey;
import '../rows/online_card_tile.dart';
import '../rows/online_card_row.dart';
import '../states/failure_style.dart';
import '../states/online_failure_band.dart';
import 'tab_play_bar.dart';

/// A flat list that shows cards as a grid: every card is an album, playlist
/// or artist. Anything with a track keeps rows.
bool isCardGrid(List<OnlineCard> cards) =>
    cards.isNotEmpty && cards.every((c) => c.kind != OnlineCardKind.track);

/// The slivers of a flat tab: the play bar and rows (numbered when the
/// plugin ranks them) or a card grid, then the footer.
List<Widget> flatTabSlivers(
  BuildContext context,
  TabLoaded tab,
  TabFlat flat, {
  required OnlineListKey listKey,
  required String installId,
  required String sourceName,
  required void Function(OnlineCard card) onPlay,
  required VoidCallback onPlayAll,
  required VoidCallback onShuffle,
  required VoidCallback onRetry,
  bool footerShown = true,
}) {
  final cards = flat.cards;
  final scaler = MediaQuery.textScalerOf(context);
  final gutter = libraryGutter(context);
  final footer = SliverToBoxAdapter(
    child: FlatTabFooter(
      tab: tab,
      installId: installId,
      sourceName: sourceName,
      onRetry: onRetry,
    ),
  );
  // Nothing yet but a next page: only the footer, which pages on.
  if (cards.isEmpty) return [if (footerShown) footer];
  if (isCardGrid(cards)) {
    final cellFooter = onlineCardFooterExtent(scaler, cards);
    return [
      SliverPadding(
        padding: const EdgeInsets.only(top: KSpace.x2),
        sliver: KCollectionGrid(
          itemCount: cards.length,
          maxTileWidth: albumCardMaxWidth,
          spacing: albumCardSpacing,
          footerExtent: cellFooter,
          padding: EdgeInsets.symmetric(horizontal: gutter),
          itemBuilder: (_, i) => OnlineCardTile(
            card: cards[i],
            listKey: listKey,
            onPlay: onPlay,
            cellFooterExtent: cellFooter,
          ),
        ),
      ),
      if (footerShown) footer,
    ];
  }
  return [
    SliverToBoxAdapter(
      child: TabPlayBar(
        count: browseQueueCards(tab).length,
        more: tab.next != null,
        onPlay: onPlayAll,
        onShuffle: onShuffle,
      ),
    ),
    SliverPadding(
      padding: EdgeInsets.symmetric(horizontal: libraryRowGutter(context)),
      sliver: SliverFixedExtentList(
        itemExtent: KMediaCard.extentOf(scaler),
        delegate: SliverChildBuilderDelegate(
          (_, i) => OnlineCardRow(
            key: onlineCardKey(cards[i]),
            card: cards[i],
            listKey: listKey,
            rank: flat.ranked ? i + 1 : null,
            positionMax: flat.ranked ? cards.length : null,
            // The row decides by kind: only a track plays.
            onPlay: () => onPlay(cards[i]),
          ),
          childCount: cards.length,
        ),
      ),
    ),
    if (footerShown) footer,
  ];
}

/// Below the last row: "Đang tải thêm…" while a next page exists, the
/// failure of a page as a compact band (rows kept), "Hết danh sách" at the
/// end; with [onLoadMore] a next page waits for its button.
class FlatTabFooter extends StatelessWidget {
  const FlatTabFooter({
    super.key,
    required this.tab,
    required this.installId,
    required this.sourceName,
    required this.onRetry,
    this.onLoadMore,
  });

  final TabLoaded tab;
  final String installId;
  final String sourceName;
  final VoidCallback onRetry;

  /// The tab no longer asks by itself: a button asks for the next page.
  final VoidCallback? onLoadMore;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final paging = tab.paging;
    if (paging is PagingFailed) {
      // A gone plugin leaves the page; nothing to show meanwhile.
      if (failureStyleOf(paging.failure.kind) ==
          OnlineFailureStyle.pluginMissing) {
        return const SizedBox.shrink();
      }
      return Padding(
        padding: const EdgeInsets.all(KSpace.x4),
        child: OnlineFailureBand(
          compact: true,
          compactMessage: l10n.onlineNextPageFailed,
          failure: paging.failure,
          retryAt: paging.retryAt,
          span: paging.span,
          installId: installId,
          sourceName: sourceName,
          onRetry: onRetry,
        ),
      );
    }
    final more = tab.next != null;
    if (more && onLoadMore != null && paging is! PagingLoading) {
      return Padding(
        padding: const EdgeInsets.all(KSpace.x4),
        child: KInlineNotice(
          icon: KIcons.rescan,
          message: l10n.cloudPagingStalled,
          actionLabel: l10n.cloudPagingReadMore,
          onAction: onLoadMore,
        ),
      );
    }
    final style = Theme.of(context).textTheme;
    return Semantics(
      liveRegion: true,
      child: Padding(
        padding: const EdgeInsets.all(KSpace.x4),
        child: more
            ? Row(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: KSpace.x2,
                children: [
                  Icon(
                    KIcons.rescan,
                    size: KIconSize.sm,
                    color: scheme.onSurfaceVariant,
                  ),
                  Flexible(
                    child: Text(
                      l10n.onlineLoadingMore,
                      style: style.bodyMedium?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              )
            : Text(
                l10n.onlineEndOfList,
                textAlign: TextAlign.center,
                style: style.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
      ),
    );
  }
}
