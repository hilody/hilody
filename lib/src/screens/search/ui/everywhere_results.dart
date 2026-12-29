import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../library/ui/selection/selection_inset.dart';
import '../../../media/domain/play_context.dart';
import '../../../online/domain/results/result_kind.dart';
import '../../../online/domain/results/search_hit.dart';
import '../../../online/domain/results/search_place.dart';
import '../../../online/state/results/everywhere_provider.dart';
import '../../../online/state/results/play_hits.dart';
import '../../../online/state/results/search_place_setting.dart';
import '../../../online/ui/results/results_chips.dart' show resultKindTitle;
import '../../../online/ui/source/tab_play_bar.dart';
import '../../../online/ui/states/failure_style.dart';
import '../../../online/ui/search/config_watch.dart';
import '../../../online/ui/states/first_page_states.dart' show fillSliver;
import '../../../online/ui/states/near_end_listener.dart';
import '../../../online/ui/states/online_failure_band.dart';
import '../../../online/ui/states/online_icons.dart';
import 'everywhere_places.dart';
import 'everywhere_slivers.dart';
import 'search_results_slivers.dart' show SearchFailedNote;

final _log = Logger('search.everywhere');

/// The results of one sent query in every place: the kind chips, then the
/// parts of "Tất cả" or the rows of the chosen chip. Key it by [query]: what
/// it has told a screen reader belongs to one search.
class EverywhereResults extends ConsumerStatefulWidget {
  const EverywhereResults({
    super.key,
    required this.query,
    required this.names,
    required this.controller,
    required this.onChipTap,
  });

  final String query;

  /// Source name of each install that can play.
  final Map<String, String> names;
  final ScrollController controller;

  /// A chip or a `›` was used.
  final VoidCallback onChipTap;

  @override
  ConsumerState<EverywhereResults> createState() => _EverywhereResultsState();
}

class _EverywhereResultsState extends ConsumerState<EverywhereResults> {
  bool _saidSearching = false;
  int _saidFailed = 0;

  EverywhereSearch get _search =>
      ref.read(everywhereProvider(widget.query).notifier);

  void _choose(ResultKind? kind) {
    widget.onChipTap();
    _search.select(kind);
  }

  Future<void> _play(
    List<SearchHit?> rows, {
    SearchHit? tapped,
    bool shuffle = false,
  }) async {
    final l10n = AppLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final failed = l10n.libraryPlayFailed;
    final result = await ref
        .read(playHitsActionProvider)
        .play(
          rows,
          tapped: tapped,
          shuffle: shuffle,
          context: PlayContext(PlayContextKind.queue, label: l10n.navSearch),
          onPlayed: _search.recordPlayed,
        );
    if (result == OnlinePlayResult.refused ||
        result == OnlinePlayResult.failed) {
      showAppSnackBarOn(messenger, failed);
    }
  }

  /// "Searching" once, then the number of sources that failed once.
  void _announce(List<PlaceStatus> places) {
    final l10n = AppLocalizations.of(context);
    final running = places.any((p) => p.state == PlaceState.running);
    final failed = places
        .skip(1)
        .where((p) => p.state == PlaceState.failed)
        .length;
    String? message;
    if (running && !_saidSearching) {
      _saidSearching = true;
      message = l10n.searchEverywhereSearching;
    } else if (!running && failed != _saidFailed) {
      _saidFailed = failed;
      if (failed > 0) message = l10n.searchPlacesFailed(failed);
    }
    if (message == null) return;
    final text = message;
    final view = View.of(context);
    final direction = Directionality.of(context);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(
        SemanticsService.sendAnnouncement(view, text, direction).catchError(
          (Object e) => _log.fine('announce failed: ${e.runtimeType}'),
        ),
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context);
    final view = ref.watch(everywhereProvider(widget.query));
    // The first frame, before the places are known.
    if (view.places.isEmpty) return const SizedBox.shrink();
    _announce(view.places);

    final kind = view.kind;
    final running = view.places.any((p) => p.state == PlaceState.running);
    final empty = view.parts.values.every((rows) => rows.isEmpty);
    final library = view.places.first;
    final sources = view.places.skip(1).toList();

    void retryAll() {
      for (final p in view.places) {
        if (p.state == PlaceState.failed) _search.retry(p.place);
      }
    }

    if (kind == null && empty) {
      if (view.places.every((p) => p.state == PlaceState.empty)) {
        return KEmpty(
          aboveDock: true,
          announce: true,
          icon: KIcons.search,
          title: l10n.searchEverywhereNoResults(widget.query),
          message: l10n.searchSourceNoResultsHint,
        );
      }
      if (!running &&
          library.state != PlaceState.failed &&
          sources.isNotEmpty &&
          sources.every(
            (p) =>
                p.failure != null &&
                failureStyleOf(p.failure!.kind) == OnlineFailureStyle.offline,
          )) {
        return KEmpty(
          aboveDock: true,
          announce: true,
          icon: onlineOfflineIcon,
          title: l10n.onlineOfflineTitle,
          message: l10n.searchSourceOfflineMessage,
          actions: [KErrorAction(label: l10n.onlineRetry, onPressed: retryAll)],
        );
      }
    }

    final rows = EverywhereRows(
      view: view,
      query: widget.query,
      names: widget.names,
      playContext: PlayContext(PlayContextKind.queue, label: l10n.navSearch),
      onPlay: (hit) => unawaited(
        _play(view.parts[ResultKind.songs] ?? const [], tapped: hit),
      ),
    );
    final gutter = libraryGutter(context);

    final List<Widget> content;
    if (empty && !running) {
      content = [
        fillSliver(
          context,
          KEmpty(
            announce: true,
            icon: KIcons.search,
            title: l10n.searchEverywhereNothing,
            message:
                ref.watch(searchOnlyResultsProvider) &&
                    sources.any((p) => p.state == PlaceState.failed)
                ? l10n.searchEverywhereHidden
                : null,
          ),
        ),
      ];
    } else if (kind == null) {
      content = [
        for (final MapEntry(key: part, value: hits) in view.parts.entries)
          if (hits.isNotEmpty)
            if (part == ResultKind.songs) ...[
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                sliver: SliverToBoxAdapter(
                  child: KSeeAllTitle(
                    text: resultKindTitle(l10n, part),
                    onSeeAll: () => _choose(part),
                    seeAllTooltip: l10n.libraryShelfSeeAll,
                    seeAllLabel: l10n.onlineSeeAllOf(
                      resultKindTitle(l10n, part),
                    ),
                  ),
                ),
              ),
              rows.songs(context, hits),
            ] else
              rows.shelf(context, part, hits, onSeeAll: () => _choose(part)),
      ];
    } else {
      final hits = view.parts[kind] ?? const <SearchHit?>[];
      final count = hits.nonNulls.length;
      content = [
        if (kind == ResultKind.songs) ...[
          SliverToBoxAdapter(
            child: TabPlayBar(
              count: count,
              more: view.canLoadMore || count < hits.length,
              onPlay: count == 0 ? null : () => unawaited(_play(hits)),
              onShuffle: count == 0
                  ? null
                  : () => unawaited(_play(hits, shuffle: true)),
            ),
          ),
          rows.songs(context, hits),
        ] else
          rows.grid(context, kind, hits),
        for (final p in sources)
          if (p case PlaceStatus(
            place: PluginPlace(:final installId),
            :final pageFailure?,
          ))
            SliverPadding(
              padding: const EdgeInsets.all(KSpace.x4),
              sliver: SliverToBoxAdapter(
                child: OnlineFailureBand(
                  compact: true,
                  failure: pageFailure,
                  retryAt: p.retryAt,
                  span: p.span,
                  installId: installId,
                  sourceName: widget.names[installId] ?? '',
                  onRetry: () => _search.retry(p.place),
                ),
              ),
            ),
      ];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.symmetric(
            horizontal: gutter,
            vertical: KSpace.x2,
          ),
          child: KChipLine(
            // A new chip is brought into view.
            key: ValueKey(kind),
            alignStart: true,
            revealIndex: kind == null ? 0 : kind.index + 1,
            children: [
              KChip(
                label: Text(l10n.searchAll),
                selected: kind == null,
                onTap: () => _choose(null),
              ),
              for (final k in ResultKind.values)
                KChip(
                  label: Text(resultKindTitle(l10n, k)),
                  selected: kind == k,
                  enabled: kind == k || view.kinds.contains(k),
                  onTap: () => _choose(k),
                ),
            ],
          ),
        ),
        // A source whose settings were just filled in is asked again, also
        // while its line is hidden.
        for (final p in sources)
          if (p.place case PluginPlace(:final installId))
            ConfigWatch(
              key: ValueKey(installId),
              installId: installId,
              identity: widget.query,
              onFixed: () => _search.retry(p.place),
              child: const SizedBox.shrink(),
            ),
        Expanded(
          child: NearEndListener(
            byScroll: view.byScroll,
            // "Tất cả" has no next page; the provider knows.
            onNearEnd: () => _search.loadMore(scrolled: view.byScroll),
            child: CustomScrollView(
              // A new chip starts at the top.
              key: ValueKey(kind),
              controller: widget.controller,
              physics: view.byScroll
                  ? const AlwaysScrollableScrollPhysics()
                  : null,
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              slivers: [
                if (library.state == PlaceState.failed)
                  SliverToBoxAdapter(
                    child: SearchFailedNote(
                      message: l10n.searchFailed,
                      onRetry: () => _search.retry(library.place),
                    ),
                  ),
                SliverToBoxAdapter(
                  child: EverywherePlaces(
                    places: sources,
                    names: widget.names,
                    onRetry: _search.retry,
                  ),
                ),
                ...content,
                const SelectionInsetSliver(),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
