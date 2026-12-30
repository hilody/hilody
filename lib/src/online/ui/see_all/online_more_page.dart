import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/detail/detail_header.dart';
import '../../../plugins/state/plugin_store_providers.dart';
import '../../domain/contract/online_card.dart';
import '../../state/browse/browse_key.dart';
import '../../state/browse/browse_queue.dart';
import '../../state/paged/more_route.dart';
import '../../state/paged/paged_key.dart';
import '../../state/paged/paged_page_controller.dart';
import '../../state/paged/paged_page_state.dart';
import '../../state/search/online_list_key.dart';
import '../../state/search/online_play.dart'
    show OnlinePlayPage, playedIdsProvider;
import '../../state/search/play_queue_cards.dart' show indexOfCard;
import '../search/online_locations.dart';
import '../search/online_source_gate.dart';
import '../source/refresh_keys.dart';
import '../states/paged_list_skeleton.dart';
import '../states/paged_page_body.dart';
import '../states/paged_play.dart';

/// The "Trang có more" page: the whole section behind a plugin's `more`
/// script, paged like the genre page (rows with a play bar, or a card grid),
/// with pull-to-refresh and F5. The call comes from the route.
class OnlineMorePage extends StatelessWidget {
  const OnlineMorePage({
    super.key,
    required this.installId,
    required this.route,
  });

  final String installId;
  final MoreRoute route;

  @override
  Widget build(BuildContext context) => OnlineSourceGate(
    installId: installId,
    builder: (context, sourceName) =>
        _Loaded(installId: installId, route: route, sourceName: sourceName),
  );
}

class _Loaded extends ConsumerStatefulWidget {
  const _Loaded({
    required this.installId,
    required this.route,
    required this.sourceName,
  });

  final String installId;
  final MoreRoute route;
  final String sourceName;

  @override
  ConsumerState<_Loaded> createState() => _LoadedState();
}

class _LoadedState extends ConsumerState<_Loaded> {
  List<OnlineCard> _queue = const [];
  OnlineListKey? _listKey;

  /// The page that opened this one, when its link says so.
  OnlinePlayPage? get _page => switch (widget.route.owner) {
    final o? => (kind: o.kind, title: o.name),
    null => null,
  };

  void _playAt(int? index, {bool shuffle = false}) {
    final listKey = _listKey;
    if (listKey == null) return;
    playPagedAt(
      context,
      ref,
      installId: widget.installId,
      listKey: listKey,
      page: _page,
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
    final route = widget.route;
    final BrowseKey browse = (
      installId: widget.installId,
      installedAt: row.installedAt,
      packageSha256: row.packageSha256,
    );
    final PagedKey key = (
      browse: browse,
      script: route.script,
      input: route.input,
    );
    final listKey = _listKey = PagedListKey(key, ownArtist: route.ownArtist);
    final state = ref.watch(onlinePagedPageProvider(key));
    final controller = ref.read(onlinePagedPageProvider(key).notifier);
    // Keeps the playing mark alive for cards that no row listens for.
    ref.watch(playedIdsProvider(listKey));
    _queue = state is PagedPageLoaded ? browseQueueCards(state.tab) : const [];
    // A failed first load leaves the header with the back button only.
    final failed = state is PagedPageFailed || state is PagedPageNeedsConfig;
    return DetailFrame(
      shellActions: false,
      title: failed ? '' : route.title,
      titleInContent: false,
      fallback: OnlineLocations.root,
      child: RefreshKeys(
        onRefresh: () => unawaited(controller.refresh()),
        child: RefreshIndicator(
          onRefresh: controller.refresh,
          child: PagedPageBody(
            state: state,
            controller: controller,
            title: route.title,
            installId: widget.installId,
            sourceName: widget.sourceName,
            listKey: listKey,
            page: _page,
            skeleton: PagedListSkeleton(
              grid: route.grid,
              kind: route.artists
                  ? KShelfSkeletonKind.artist
                  : KShelfSkeletonKind.playlist,
            ),
            emptyMessage: AppLocalizations.of(context).onlineDetailEmpty,
            onPlay: (card) => _playAt(indexOfCard(_queue, card)),
            onPlayAll: () => _playAt(null),
            onShuffle: () => playPagedShuffle(
              context,
              ref,
              installId: widget.installId,
              listKey: listKey,
              page: _page,
              sourceName: widget.sourceName,
              queue: _queue,
              mounted: () => mounted,
            ),
            // A sections answer has no ref to open: no `›` (not paged).
          ),
        ),
      ),
    );
  }
}
