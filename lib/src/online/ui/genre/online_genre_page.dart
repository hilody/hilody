import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/detail/detail_header.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/genre_list.dart';
import '../../domain/contract/online_card.dart';
import '../../state/browse/browse_key.dart';
import '../../state/browse/browse_queue.dart';
import '../../state/genre/genre_key.dart';
import '../../state/paged/paged_key.dart';
import '../../state/paged/paged_page_controller.dart';
import '../../state/paged/paged_page_state.dart';
import '../../state/search/online_list_key.dart';
import '../../state/search/online_play.dart' show playedIdsProvider;
import '../../state/search/play_queue_cards.dart' show indexOfCard;
import '../../state/see_all/see_all_ref.dart';
import '../search/online_locations.dart';
import '../see_all/section_opener.dart';
import '../search/online_source_gate.dart';
import '../states/paged_page_body.dart';
import '../states/paged_play.dart';
import '../states/readable_width.dart';
import '../states/results_skeleton.dart';
import 'genre_head_line.dart';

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
  PagedKey? _key;

  OnlineListKey get _listKey => PagedListKey(_key!);

  void _playAt(int index, {bool shuffle = false}) {
    if (_key == null) return;
    playPagedAt(
      context,
      ref,
      installId: widget.installId,
      listKey: _listKey,
      page: null,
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
    final PagedKey key = _key = genrePageKey(browse, widget.input);
    final state = ref.watch(onlinePagedPageProvider(key));
    final controller = ref.read(onlinePagedPageProvider(key).notifier);
    // Keeps the playing mark alive for cards that no row listens for.
    ref.watch(playedIdsProvider(_listKey));
    final l10n = AppLocalizations.of(context);
    final genre = widget.genre;
    final title = genre?.title ?? l10n.onlineGenresTitle;
    final head = GenreHeadLine(
      sourceName: widget.sourceName,
      group: genre?.group ?? l10n.onlineGenresTitle,
      seed: genre?.title,
    );
    _queue = state is PagedPageLoaded ? browseQueueCards(state.tab) : const [];
    // A failed first load leaves the header with the back button only.
    final failed = state is PagedPageFailed || state is PagedPageNeedsConfig;
    return DetailFrame(
      title: failed ? '' : title,
      titleInContent: false,
      fallback: OnlineLocations.root,
      child: ReadableWidth(
        child: PagedPageBody(
          state: state,
          controller: controller,
          title: title,
          installId: widget.installId,
          sourceName: widget.sourceName,
          listKey: _listKey,
          page: null,
          skeleton: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(child: head),
              const SliverToBoxAdapter(child: ResultsSkeleton()),
            ],
          ),
          head: head,
          emptyMessage: l10n.onlineDetailEmpty,
          onPlay: (card) => _playAt(indexOfCard(_queue, card)),
          onPlayAll: () => _playAt(0),
          onShuffle: () => playPagedShuffle(
            context,
            ref,
            installId: widget.installId,
            listKey: _listKey,
            page: null,
            sourceName: widget.sourceName,
            queue: _queue,
            mounted: () => mounted,
          ),
          onSeeAll: sectionOpener(
            context,
            widget.installId,
            (section) => GenreSeeAll(widget.input, section),
          ),
        ),
      ),
    );
  }
}
