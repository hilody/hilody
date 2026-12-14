import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:kanaru_ui/kanaru_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/home/home_see_all_list.dart';
import '../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../library/ui/browse/page_ticker_listener.dart';
import '../../../../library/ui/browse/play_actions.dart';
import '../../../../library/ui/browse/play_shuffle_buttons.dart';
import '../../../../library/ui/detail/detail_header.dart';
import '../../../../library/ui/selection/select_all_claim.dart';
import '../../../../library/ui/songs/song_tile.dart';
import '../../../../media/domain/play_context.dart';
import '../../../../media/domain/track_id.dart';
import '../../../../media/domain/track_info.dart';
import '../../home_locations.dart';
import 'home_see_all_body.dart';

/// A see-all page of songs: header with back and the shelf's title, an
/// optional [chips] row, the bar `[▶] [⤮] · N songs` and the rows.
///
/// `N`, ▶ and ⤮ cover every key of the capped list, loaded or not; a tap on
/// row `i` plays the same list from `i`. The rows are the pages loaded so
/// far. The list comes from [provider] (one of the four see-all lists); the
/// play context is the Home shelf [shelfId] named [title].
class HomeSongListPage extends ConsumerStatefulWidget {
  const HomeSongListPage({
    super.key,
    required this.title,
    required this.shelfId,
    required this.provider,
    required this.emptyText,
    this.chips,
  });

  final String title;
  final String shelfId;
  final NotifierProvider<
    HomeSeeAllList<TrackId, TrackInfo>,
    HomeSeeAllState<TrackId, TrackInfo>
  >
  provider;
  final String emptyText;

  /// Shown between the header and the bar (the Mới thêm window chips).
  final Widget? chips;

  @override
  ConsumerState<HomeSongListPage> createState() => _HomeSongListPageState();
}

class _HomeSongListPageState extends ConsumerState<HomeSongListPage>
    with PageTickerListener<HomeSongListPage> {
  late final SelectAllClaim _claim;
  late List<TrackId> _ids;

  @override
  void syncPageActivity() => _claim.sync(pageOnTop, _ids, () => mounted);

  @override
  void initState() {
    super.initState();
    _claim = SelectAllClaim(context, ref);
  }

  @override
  void dispose() {
    _claim.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(widget.provider);
    final list = ref.read(widget.provider.notifier);
    _ids = state.ready ? state.keys : const [];
    syncPageActivity();
    final playContext = PlayContext(
      PlayContextKind.home,
      ref: widget.shelfId,
      label: widget.title,
    );
    return DetailFrame(
      title: widget.title,
      titleInContent: false,
      fallback: HomeLocations.root,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (widget.chips case final chips?)
            Padding(
              padding: EdgeInsets.fromLTRB(
                libraryGutter(context),
                KSpace.x1,
                libraryGutter(context),
                KSpace.x1,
              ),
              child: chips,
            ),
          if (state.ready && state.keys.isNotEmpty)
            _Bar(state: state, playContext: playContext),
          Expanded(
            child: HomeSeeAllBody<TrackId, TrackInfo>(
              state: state,
              onRetry: list.retry,
              onLoadNext: list.loadNext,
              emptyIcon: KIcons.songs,
              emptyText: widget.emptyText,
              rows: (context, rows) => [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(
                    libraryRowGutter(context),
                    0,
                    libraryRowGutter(context),
                    KSpace.x4,
                  ),
                  sliver: SliverFixedExtentList(
                    itemExtent: KMediaCard.extentOf(
                      MediaQuery.textScalerOf(context),
                    ),
                    delegate: SliverChildBuilderDelegate(
                      (context, i) => SongTile(
                        // Keyed by track: a row whose index now holds another
                        // song starts over.
                        key: ValueKey(rows[i].id),
                        info: rows[i],
                        index: i,
                        ids: state.keys,
                        playContext: playContext,
                      ),
                      childCount: rows.length,
                      addAutomaticKeepAlives: false,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// `[▶] [⤮] · N songs`, the bar of the library song lists without sort and
/// filter: the order is the shelf's.
class _Bar extends ConsumerWidget {
  const _Bar({required this.state, required this.playContext});

  final HomeSeeAllState<TrackId, TrackInfo> state;
  final PlayContext playContext;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final theme = Theme.of(context);
    final ids = state.keys;
    final enabled = ids.isNotEmpty;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: libraryBarGutter(context)),
      child: SizedBox(
        height: KListSortFilterBar.height,
        child: Row(
          children: [
            PlayShuffleButtons(
              playLabel: l10n.libraryPlayAll,
              onPlay: enabled
                  ? () => playAll(ref, context, ids, playContext)
                  : null,
              onShuffle: enabled
                  ? () => shuffleAll(ref, context, ids, playContext)
                  : null,
            ),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.only(left: KSpace.x3),
                child: Text(
                  l10n.librarySongCount(ids.length),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
