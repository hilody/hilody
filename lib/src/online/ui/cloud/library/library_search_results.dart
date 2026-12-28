import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
// reuse-ok: ui-no-data: only the type CloudAccountView
import '../../../../library/data/cloud/cloud_accounts_query.dart';
import '../../../../library/state/cloud/browse/cloud_search_controller.dart';
import '../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../library/ui/selection/selection_inset.dart';
import '../../../../media/domain/play_context.dart';
import '../../rows/online_section.dart' show sectionTitleSliver;
import '../../source/refresh_keys.dart';
import '../../states/results_skeleton.dart';
import '../cloud_kinds.dart';
import '../cloud_routes.dart';
import '../page/cloud_page_states.dart';
import 'cloud_play.dart';
import 'cloud_song_row.dart';
import 'library_card_grid.dart';

const _maxSearchSongs = 5;

/// Grouped search results for a structured cloud music library:
/// at most 5 songs, followed by albums shelf and artists shelf.
class LibrarySearchResults extends ConsumerWidget {
  const LibrarySearchResults({
    super.key,
    required this.kind,
    required this.account,
    required this.query,
  });

  final CloudKind kind;
  final CloudAccountView account;
  final String query;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final provider = cloudLibrarySearchProvider(kind.name);
    final state = ref.watch(provider);
    void retry() => ref.read(provider.notifier).setQuery(query);
    Future<void> refresh() => ref.read(provider.notifier).refresh(query);
    final busyError =
        state is CloudSearchFailure &&
            state.error.kind == SourceErrorKind.rateLimited
        ? state.error
        : null;
    final child = switch (state) {
      CloudSearchIdle() => const SizedBox.shrink(),
      CloudSearchLoading() => const ResultsSkeleton(),
      CloudSearchOffline() => CloudOfflineView(onRetry: retry),
      CloudSearchFailure(:final error)
          when error.kind == SourceErrorKind.authFailed =>
        CloudNeedsLoginView(
          kind: kind,
          accountName: account.name,
          onSignIn: () => openCloudAccountPage(context, kind.name, account.uid),
        ),
      CloudSearchFailure(:final error)
          when error.kind == SourceErrorKind.rateLimited =>
        RefreshKeys(
          onRefresh: () => unawaited(refresh()),
          child: CloudServerBusyView(
            kind: kind,
            accountName: account.name,
            onRefresh: refresh,
          ),
        ),
      CloudSearchFailure(:final error) => CloudUnreachableView(
        kind: kind,
        accountName: account.name,
        error: error,
        onRetry: retry,
        onSignInAgain: () => signInCloudAccountAgain(context, kind, account),
      ),
      CloudSearchFolderResults() => const SizedBox.shrink(),
      CloudSearchLibraryResults() when state.isEmpty && !state.hasMoreSongs =>
        KEmpty(
          aboveDock: true,
          icon: KIcons.search,
          title: l10n.cloudSearchEmptyTitle(state.query),
          message: l10n.cloudSearchEmptyMessage(account.name),
        ),
      // Nothing yet, with pages left: the first load stopped at its limit.
      CloudSearchLibraryResults() when state.isEmpty => Align(
        alignment: Alignment.topCenter,
        child: CloudPagingFooter(
          loadingMore: state.loadingMoreSongs,
          hasMore: true,
          offline: state.loadMoreOffline,
          error: state.loadMoreError,
          stalled: !state.loadingMoreSongs,
          empty: true,
          onRetry: () => unawaited(ref.read(provider.notifier).loadMore()),
        ),
      ),
      CloudSearchLibraryResults() => _ResultsList(
        kind: kind,
        account: account,
        state: state,
      ),
    };
    return CloudBusyAutoReloader(
      busy: busyError != null,
      hasContent: state is CloudSearchLibraryResults,
      retryAfter: busyError?.retryAfter,
      scopeKey: (account.uid, query.trim()),
      onReload: () => unawaited(refresh()),
      child: child,
    );
  }
}

class _ResultsList extends ConsumerWidget {
  const _ResultsList({
    required this.kind,
    required this.account,
    required this.state,
  });

  final CloudKind kind;
  final CloudAccountView account;
  final CloudSearchLibraryResults state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final gutter = libraryGutter(context);
    final scaler = MediaQuery.textScalerOf(context);
    final shelfWidth = KLayout.shelfCard(
      FormFactor.of(context),
      MediaQuery.textScalerOf(context),
    );
    final songs = state.result.songs.items.take(_maxSearchSongs).toList();
    final albums = state.result.albums.items;
    final artists = state.result.artists.items;
    final listKey = 'cloud:search:${account.uid}:${state.query}';

    return CustomScrollView(
      slivers: [
        if (songs.isNotEmpty) ...[
          sectionTitleSliver(l10n.libraryTabSongs, gutter),
          SliverPadding(
            padding: EdgeInsets.symmetric(
              horizontal: libraryRowGutter(context),
            ),
            sliver: SliverFixedExtentList(
              itemExtent: KMediaCard.extentOf(scaler),
              delegate: SliverChildBuilderDelegate(
                (_, i) => CloudSongRow(
                  key: ValueKey(songs[i].locator),
                  kind: kind,
                  accountUid: account.uid,
                  accountName: account.name,
                  listKey: listKey,
                  song: songs[i],
                  showAlbum: true,
                  onPlay: () => unawaited(
                    playCloudSongs(
                      ProviderScope.containerOf(context, listen: false),
                      context,
                      accountUid: account.uid,
                      listKey: listKey,
                      items: songs,
                      startIndex: i,
                      playContext: PlayContext(
                        PlayContextKind.songs,
                        label: account.name,
                      ),
                    ),
                  ),
                ),
                childCount: songs.length,
              ),
            ),
          ),
        ],
        if (albums.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.only(bottom: KSpace.x3),
            sliver: SliverToBoxAdapter(
              child: KShelf(
                title: l10n.libraryTabAlbums,
                itemCount: albums.length,
                itemWidth: shelfWidth,
                height:
                    shelfWidth + KGridCard.footerExtent(scaler, filled: true),
                padding: EdgeInsets.symmetric(horizontal: gutter),
                itemBuilder: (_, i) => CloudAlbumTile(
                  kind: kind,
                  account: account,
                  album: albums[i],
                ),
              ),
            ),
          ),
        if (artists.isNotEmpty)
          SliverPadding(
            padding: const EdgeInsets.only(bottom: KSpace.x3),
            sliver: SliverToBoxAdapter(
              child: KShelf(
                title: l10n.libraryTabArtists,
                itemCount: artists.length,
                itemWidth: shelfWidth,
                height: shelfWidth + KGridCard.footerExtent(scaler),
                padding: EdgeInsets.symmetric(horizontal: gutter),
                itemBuilder: (_, i) => CloudArtistTile(
                  kind: kind,
                  account: account,
                  artist: artists[i],
                ),
              ),
            ),
          ),
        const SelectionInsetSliver(),
      ],
    );
  }
}
