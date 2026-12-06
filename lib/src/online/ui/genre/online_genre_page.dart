import 'dart:async';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/detail/detail_header.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/genre_list.dart';
import '../../domain/contract/online_card.dart';
import '../../state/browse/browse_key.dart';
import '../../state/browse/browse_queue.dart';
import '../../state/genre/genre_key.dart';
import '../../state/genre/genre_page_controller.dart';
import '../../state/genre/genre_page_state.dart';
import '../../state/genre/genre_tab.dart';
import '../../state/search/online_list_key.dart';
import '../../state/search/online_play.dart' show playedIdsProvider;
import '../../state/search/play_queue_cards.dart' show indexOfCard;
import '../../state/see_all/see_all_ref.dart';
import '../detail/detail_failure_views.dart';
import '../search/online_locations.dart';
import '../search/online_source_gate.dart';
import '../search/play_feedback.dart';
import '../source/tab_body_slivers.dart';
import '../states/results_skeleton.dart';
import 'genre_head_line.dart';
import 'genre_readable.dart';
import 'near_end_listener.dart';

/// The page of one genre: a single list answer is a flat list with a play
/// bar, every row and paging; several sections read like a Khám phá tab with
/// `›` to Xem tất cả. [genre] is the tile the user tapped: the only title,
/// group and colour a page that cannot load has.
class OnlineGenrePage extends StatelessWidget {
  const OnlineGenrePage({
    super.key,
    required this.installId,
    required this.input,
    this.genre,
  });

  final String installId;

  /// The genre's own input, as the route carried it.
  final String input;
  final OnlineGenre? genre;

  @override
  Widget build(BuildContext context) => OnlineSourceGate(
    installId: installId,
    builder: (context, sourceName) => _Loaded(
      installId: installId,
      input: input,
      genre: genre,
      sourceName: sourceName,
    ),
  );
}

class _Loaded extends ConsumerStatefulWidget {
  const _Loaded({
    required this.installId,
    required this.input,
    required this.genre,
    required this.sourceName,
  });

  final String installId;
  final String input;
  final OnlineGenre? genre;
  final String sourceName;

  @override
  ConsumerState<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends ConsumerState<_Loaded> {
  List<OnlineCard> _queue = const [];
  GenreKey? _key;

  OnlineListKey get _listKey => GenreListKey(_key!);

  void _playAt(int index, {bool shuffle = false}) {
    if (_key == null || index < 0 || index >= _queue.length) return;
    playOnlineCard(
      context,
      ref,
      installId: widget.installId,
      listKey: _listKey,
      sourceName: widget.sourceName,
      queue: _queue,
      index: index,
      shuffle: shuffle,
      mounted: () => mounted,
    );
  }

  @override
  Widget build(BuildContext context) {
    final row = ref.watch(installedPluginProvider(widget.installId)).value;
    if (row == null) return const SizedBox.shrink();
    final BrowseKey browse = (
      installId: widget.installId,
      installedAt: row.installedAt,
      packageSha256: row.packageSha256,
    );
    final GenreKey key = _key = (browse: browse, input: widget.input);
    final state = ref.watch(onlineGenrePageProvider(key));
    final controller = ref.read(onlineGenrePageProvider(key).notifier);
    // Keeps the playing mark alive for cards that no row listens for.
    ref.watch(playedIdsProvider(_listKey));
    final l10n = AppLocalizations.of(context);
    final genre = widget.genre;
    final title = genre?.title ?? l10n.onlineGenresTitle;
    final head = GenreHeadLine(
      sourceName: widget.sourceName,
      group: genre?.group ?? l10n.onlineGenresTitle,
      color: genre?.color,
    );
    _queue = state is GenrePageLoaded ? browseQueueCards(state.tab) : const [];
    // A failed first load leaves the header with the back button only.
    final failed = state is GenrePageFailed || state is GenrePageNeedsConfig;
    return DetailFrame(
      title: failed ? '' : title,
      titleInContent: false,
      fallback: OnlineLocations.root,
      child: GenreReadable(
        child: switch (state) {
          GenrePageLoading() => CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: head),
              const SliverToBoxAdapter(child: ResultsSkeleton()),
            ],
          ),
          GenrePageNeedsConfig(:final fieldTitles) => DetailNeedsConfigView(
            installId: widget.installId,
            sourceName: widget.sourceName,
            fieldTitles: fieldTitles,
          ),
          GenrePageFailed(:final failure, :final retryAt, :final span) =>
            DetailFailedView(
              failure: failure,
              name: title,
              installId: widget.installId,
              sourceName: widget.sourceName,
              retryAt: retryAt,
              span: span,
              onRetry: () => unawaited(controller.retry()),
            ),
          GenrePageLoaded(:final tab) => NearEndListener(
            // Ignored while one loads, when none is left, and for sections.
            onNearEnd: controller.loadMore,
            child: CustomScrollView(
              slivers: [
                if (!genreTabIsEmpty(tab)) SliverToBoxAdapter(child: head),
                ...tabBodySlivers(
                  context,
                  tab,
                  listKey: _listKey,
                  installId: widget.installId,
                  sourceName: widget.sourceName,
                  title: title,
                  emptyMessage: l10n.onlineDetailEmpty,
                  onPlay: (card) => _playAt(indexOfCard(_queue, card)),
                  onPlayAll: () => _playAt(0),
                  onShuffle: () {
                    if (_queue.isEmpty) return;
                    _playAt(
                      math.Random().nextInt(_queue.length),
                      shuffle: true,
                    );
                  },
                  onRetry: () => unawaited(controller.retry()),
                  onSeeAll: (section) => context.push<void>(
                    OnlineLocations.seeAll(
                      widget.installId,
                      GenreSeeAll(widget.input, section),
                    ),
                  ),
                ),
              ],
            ),
          ),
        },
      ),
    );
  }
}
