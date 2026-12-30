import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/gen/app_localizations.dart';
import '../../../extension/state/extension_providers.dart';
import '../../../library/state/cloud/cloud_account_states_impl.dart'
    show CloudAccountView;
import '../../../library/ui/browse/library_list_scaffold.dart';
import '../../../library/domain/search/library_search.dart';
import '../../../library/state/library_search_provider.dart';
import '../../../library/ui/selection/selection_inset.dart';
import '../../../library/ui/steady_sliver.dart';
import '../../../media/domain/play_context.dart';
import '../../../online/domain/failure/online_failure.dart';
import '../../../online/domain/results/result_kind.dart';
import '../../../online/domain/results/result_order.dart';
import '../../../online/domain/results/search_hit.dart';
import '../../../online/domain/results/search_place.dart';
import '../../../online/state/results/everywhere_provider.dart';
import '../../../online/state/results/play_hits.dart';
import '../../../online/state/results/search_cloud_accounts.dart';
import '../../../online/state/results/search_place_setting.dart';
import '../../../online/state/results/search_scope.dart';
import '../../../plugins/state/plugin_actions_provider.dart';
import '../../../online/ui/cloud/cloud_kinds.dart';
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

  /// The library gives at most [librarySearchCardLimit] rows of a kind: the
  /// sentence of the Library's own search when more match.
  Widget? _capped(BuildContext context, ResultKind kind, int songs) {
    final l10n = AppLocalizations.of(context);
    final (total, text) = switch (kind) {
      ResultKind.songs => (songs, l10n.searchSongsCapped),
      ResultKind.albums => (
        ref.watch(librarySearchAlbumsProvider(widget.query)).value?.total ?? 0,
        l10n.searchAlbumsCapped,
      ),
      ResultKind.artists => (
        ref.watch(librarySearchArtistsProvider(widget.query)).value?.total ?? 0,
        l10n.searchArtistsCapped,
      ),
      ResultKind.playlists => (0, null),
    };
    if (text == null || total <= librarySearchCardLimit) return null;
    final theme = Theme.of(context);
    return SliverPadding(
      padding: const EdgeInsets.all(KSpace.x4),
      sliver: SliverToBoxAdapter(
        child: Text(
          text(librarySearchCardLimit, total),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  /// "Searching" once, then the number of sources that failed once.
  void _announce(List<PlaceStatus> places) {
    final l10n = AppLocalizations.of(context);
    final running = places.any((p) => p.state == PlaceState.running);
    final failed = places
        .skip(1)
        .where((p) => p.state == PlaceState.failed || p.pageFailure != null)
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

  /// The next page of a cloud account that failed, as the strip of a source. A
  /// refused sign-in has no retry: it is renewed on the Cloud page.
  Widget _cloudBand(PlaceStatus p, OnlineFailure failure, String name) {
    final l10n = AppLocalizations.of(context);
    final needsLogin = failure.kind == OnlineFailureKind.authFailed;
    final offline = failure.kind == OnlineFailureKind.network;
    final reason = cloudFailureReason(l10n, failure.kind, name);
    return SliverPadding(
      padding: const EdgeInsets.all(KSpace.x4),
      sliver: SliverToBoxAdapter(
        child: KInlineNotice(
          tone: KInlineNoticeTone.error,
          icon: offline ? onlineOfflineIcon : onlineErrorIcon,
          message: offline
              ? l10n.onlineOfflineTitle
              : reason == null
              ? l10n.onlineServerDownTitle(name)
              // The reason for unreadable data names the account itself.
              : failure.kind == OnlineFailureKind.invalidOutput
              ? reason
              : '$name: $reason',
          actionLabel: needsLogin ? null : l10n.onlineRetry,
          onAction: needsLogin ? null : () => _search.retry(p.place),
        ),
      ),
    );
  }

  /// [Đã ghim | Tất cả]; with nothing pinned "Đã ghim" is dimmed.
  Widget _scope(BuildContext context, {required bool pinned}) {
    final l10n = AppLocalizations.of(context);
    final segments = [
      KSegment(
        value: true,
        label: l10n.searchPlacePinned,
        enabled: ref.watch(searchHasPinnedPlaceProvider) ?? true,
      ),
      KSegment(value: false, label: l10n.searchAll),
    ];
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxWidth: KSegmented.compactWidthOf(context, segments),
      ),
      child: KSegmented<bool>(
        compact: true,
        semanticLabel: l10n.searchScopeLabel,
        segments: segments,
        value: pinned,
        onChanged: (value) => setSearchPinnedOnly(ref, value),
      ),
    );
  }

  Widget _chips(EverywhereView view, double gutter) {
    final l10n = AppLocalizations.of(context);
    final kind = view.kind;
    return Padding(
      padding: EdgeInsets.symmetric(horizontal: gutter, vertical: KSpace.x2),
      child: KChipLine(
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
    );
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
    final scope = ref.watch(everywhereScopeProvider);
    final oneAccount = scope.account != null;
    // A failed account has nothing to narrow.
    final chips =
        !oneAccount ||
        !sources.any((p) => p.state == PlaceState.failed || p.retrying);

    void retryAll() {
      for (final p in view.places) {
        if (p.state == PlaceState.failed) _search.retry(p.place);
      }
    }

    final clouds = <String, SearchCloudAccount>{
      for (final account
          in ref.watch(searchCloudAccountsProvider) ??
              const <CloudAccountView>[])
        if (cloudKindOf(ref.watch(extensionRegistryProvider), account.kind)
            case final cloud?)
          account.uid: (kind: cloud, account: account),
    };

    if (kind == null && empty) {
      // Not with "Đã ghim": the way back to every place must stay.
      if (!scope.pinned &&
          view.places.every((p) => p.state == PlaceState.empty)) {
        return KEmpty(
          aboveDock: true,
          announce: true,
          icon: KIcons.search,
          title: oneAccount
              ? l10n.searchSourceNoResults(
                  widget.query,
                  clouds[scope.account]?.account.name ?? '',
                )
              : l10n.searchEverywhereNoResults(widget.query),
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
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (chips) _chips(view, libraryGutter(context)),
            Expanded(
              child: KEmpty(
                aboveDock: true,
                announce: true,
                icon: onlineOfflineIcon,
                title: l10n.onlineOfflineTitle,
                message: l10n.searchSourceOfflineMessage,
                actions: [
                  KErrorAction(label: l10n.onlineRetry, onPressed: retryAll),
                ],
              ),
            ),
          ],
        );
      }
    }

    final rows = EverywhereRows(
      view: view,
      query: widget.query,
      names: widget.names,
      clouds: clouds,
      marked: !oneAccount,
      playContext: PlayContext(PlayContextKind.queue, label: l10n.navSearch),
      onPlay: (hit) => unawaited(
        _play(view.parts[ResultKind.songs] ?? const [], tapped: hit),
      ),
    );
    final gutter = libraryGutter(context);

    // A later run that failed: under the list, "Có kết quả" or not.
    final bands = <Widget>[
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
      for (final p in sources)
        if (p
            case PlaceStatus(
              place: CloudPlace(:final accountUid),
              :final pageFailure?,
            )
            when clouds.containsKey(accountUid))
          _cloudBand(p, pageFailure, clouds[accountUid]!.account.name),
    ];
    // A part nothing has filled yet holds its place while a place is still
    // asked, so one that answers late does not push in above the others.
    // A source asked again does not count once something is shown.
    final waiting =
        empty ||
        view.places.any((p) => p.state == PlaceState.running && !p.retrying);
    List<SearchHit?> held(ResultKind part, List<SearchHit?> hits) =>
        hits.isEmpty && running && waiting
        ? List.filled(
            kind == null && part == ResultKind.songs
                ? everywhereSongRows
                : skeletonsPerPlace,
            null,
          )
        : hits;

    final only = ref.watch(searchOnlyResultsProvider);
    final List<Widget> content;
    if (empty &&
        !running &&
        oneAccount &&
        sources.any((p) => p.state == PlaceState.failed)) {
      // Its line above says it already.
      content = bands;
    } else if (empty && !running) {
      final nothing = KEmpty(
        announce: true,
        icon: KIcons.search,
        title: l10n.searchEverywhereNothing,
        message: only && sources.any((p) => p.state == PlaceState.failed)
            ? l10n.searchEverywhereHidden
            : null,
      );
      content = [
        // A strip below a filled screen would be out of sight.
        bands.isEmpty
            ? fillSliver(context, nothing)
            : SliverToBoxAdapter(child: nothing),
        ...bands,
      ];
    } else if (kind == null) {
      content = [
        // Every part stays in the list, empty or not, so that one which
        // leaves or arrives above the rows seen can be made up for.
        for (final MapEntry(key: part, value: found) in view.parts.entries)
          if (held(part, found) case final hits)
            SteadySliver(
              key: ValueKey(part),
              content: '${hits.length}',
              growsAtEnd: true,
              child: hits.isEmpty
                  ? const SliverToBoxAdapter()
                  : part != ResultKind.songs
                  ? rows.shelf(
                      context,
                      part,
                      hits,
                      onSeeAll: () => _choose(part),
                    )
                  : SliverMainAxisGroup(
                      slivers: [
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
                      ],
                    ),
            ),
      ];
    } else {
      final hits = held(kind, view.parts[kind] ?? const []);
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
        ?_capped(context, kind, view.librarySongCount),
        ...bands,
      ];
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (chips) _chips(view, gutter),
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
          child: KScrollInkSurface(
            // A touch or a scroll: no new order under the user's eyes.
            child: Listener(
              onPointerDown: (_) => _search.keepOrder(),
              onPointerSignal: (_) => _search.keepOrder(),
              child: NotificationListener<ScrollUpdateNotification>(
                onNotification: (_) {
                  _search.keepOrder();
                  return false;
                },
                child: NearEndListener(
                  byScroll: view.byScroll,
                  // "Tất cả" has no next page; the provider knows.
                  onNearEnd: () => _search.loadMore(scrolled: view.byScroll),
                  child: CustomScrollView(
                    // A new chip or a new order starts at the top. Not by a
                    // `ref.listen`: it would keep the search running while the
                    // screen is covered.
                    key: ValueKey((kind, view.sorts)),
                    controller: widget.controller,
                    physics: view.byScroll
                        ? const AlwaysScrollableScrollPhysics()
                        : null,
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    slivers: [
                      if (library.state == PlaceState.failed)
                        SliverToBoxAdapter(
                          child: SearchFailedNote(
                            message: l10n.searchFailed,
                            onRetry: () => _search.retry(library.place),
                          ),
                        ),
                      EverywherePlaces(
                        places: view.locked ? sources : const [],
                        names: widget.names,
                        clouds: clouds,
                        onRetry: _search.retry,
                        single: oneAccount,
                        scope:
                            !oneAccount &&
                                ref.watch(pluginStreamingUnlockedProvider)
                            ? _scope(context, pinned: scope.pinned)
                            : null,
                      ),
                      ...content,
                      const SelectionInsetSliver(),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
