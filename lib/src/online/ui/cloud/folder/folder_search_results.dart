import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/cloud/browse/cloud_search_controller.dart';
import '../../../../library/state/cloud/browse/folder_browse_controller.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../library/ui/selection/selection_inset.dart';
import '../../../../media/domain/play_context.dart';
import '../../rows/online_section.dart' show sectionTitleSliver;
import '../../source/refresh_keys.dart';
import '../../states/near_end_listener.dart';
import '../../states/skeleton_title_bar.dart';
import '../cloud_kinds.dart';
import '../cloud_routes.dart';
import '../library/cloud_play.dart';
import '../library/cloud_song_row.dart';
import '../library/library_card_grid.dart' show CloudPagingFooter;
import '../page/cloud_page_states.dart';
import 'folder_cloud_menu.dart';
import 'folder_cloud_row.dart';

/// The pause the source asked of the search, whether it failed as a whole or
/// at a next page.
SourceError? folderSearchBusy(CloudSearchState state) {
  final error = switch (state) {
    CloudSearchFailure(:final error) => error,
    CloudSearchFolderResults(:final loadMoreError) => loadMoreError,
    _ => null,
  };
  return error?.kind == SourceErrorKind.rateLimited ? error : null;
}

/// Search results for a folder-capable cloud account (local filter of listed
/// names on WebDAV, or paginated server search when supported).
class FolderSearchResults extends ConsumerWidget {
  const FolderSearchResults({
    super.key,
    required this.kind,
    required this.account,
    required this.query,
    required this.onOpenFolder,
    this.busyNoticeShown = false,
  });

  final CloudKind kind;
  final CloudAccountView account;
  final String query;
  final ValueChanged<CloudFolder> onOpenFolder;
  final bool busyNoticeShown;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final provider = cloudFolderSearchProvider(kind.name);
    final state = ref.watch(provider);
    Future<void> refresh() => ref.read(provider.notifier).refresh(query);
    // Not `setQuery`, which would drop the folder searched.
    void retry() => unawaited(refresh());
    final folderId = ref.read(provider.notifier).folderId;
    final folderName = folderId == null
        ? null
        : ref.watch(
            folderBrowseControllerProvider(kind.name).select(
              (s) => s.currentFolderId == folderId ? s.trail.last.name : null,
            ),
          );
    final ownBusy = kind.entry.busyTexts != null;
    final busyError = state is CloudSearchFailure || ownBusy
        ? folderSearchBusy(state)
        : null;
    void readOn() {
      final now = ref.read(provider);
      unawaited(
        now is CloudSearchFolderResults && now.hasMore
            ? ref.read(provider.notifier).loadMore()
            : refresh(),
      );
    }

    final CloudListBusy? listBusy = ownBusy && busyError != null
        ? (error: busyError, ends: null, onRetry: readOn)
        : null;
    final child = switch (state) {
      CloudSearchIdle() => const SizedBox.shrink(),
      CloudSearchLoading() => const _FolderSearchSkeleton(),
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
            showNotice: !busyNoticeShown || listBusy != null,
            list: listBusy,
          ),
        ),
      CloudSearchFailure(:final error) => CloudUnreachableView(
        kind: kind,
        accountName: account.name,
        error: error,
        onRetry: retry,
        onSignInAgain: () => signInCloudAccountAgain(context, kind, account),
      ),
      CloudSearchLibraryResults() => const SizedBox.shrink(),
      CloudSearchFolderResults(serverError: null)
          when state.isEmpty && !state.hasMore =>
        KEmpty(
          aboveDock: true,
          icon: KIcons.search,
          title: l10n.cloudSearchEmptyTitle(state.query),
          message: l10n.cloudSearchEmptyMessage(folderName ?? account.name),
        ),
      CloudSearchFolderResults() => _resultsList(
        ref,
        state,
        listBusy,
        folderName: folderName,
        onRetry: retry,
      ),
    };
    return CloudBusyAutoReloader(
      busy: busyError != null,
      hasContent: switch (state) {
        CloudSearchFolderResults(:final loadMoreError, :final loadingMore) =>
          !ownBusy || loadMoreError == null && !loadingMore,
        _ => false,
      },
      retryAfter: busyError?.retryAfter,
      capped: !ownBusy,
      scopeKey: (account.uid, query.trim()),
      onReload: ownBusy ? readOn : () => unawaited(refresh()),
      child: child,
    );
  }

  Widget _resultsList(
    WidgetRef ref,
    CloudSearchFolderResults state,
    CloudListBusy? listBusy, {
    required String? folderName,
    required VoidCallback onRetry,
  }) {
    final list = _FolderResultsList(
      kind: kind,
      account: account,
      state: state,
      onOpenFolder: onOpenFolder,
      folderName: folderName,
      onRetry: onRetry,
      onLoadMore: () => unawaited(
        ref.read(cloudFolderSearchProvider(kind.name).notifier).loadMore(),
      ),
    );
    if (kind.entry.busyTexts == null) return list;
    return KStripOverList(
      strip: listBusy == null
          ? null
          : CloudServerBusyNotice(
              kind: kind,
              accountName: account.name,
              list: listBusy,
            ),
      list: list,
    );
  }
}

class _FolderResultsList extends ConsumerWidget {
  const _FolderResultsList({
    required this.kind,
    required this.account,
    required this.state,
    required this.onOpenFolder,
    required this.onLoadMore,
    required this.folderName,
    required this.onRetry,
  });

  final CloudKind kind;
  final CloudAccountView account;
  final CloudSearchFolderResults state;
  final ValueChanged<CloudFolder> onOpenFolder;
  final VoidCallback onLoadMore;
  final String? folderName;

  /// Asks the server again after it did not answer.
  final VoidCallback onRetry;

  String _parentPathFor(List<FolderTrailEntry> parentTrail) {
    if (parentTrail.isNotEmpty) {
      return [account.name, for (final t in parentTrail) t.name].join(' › ');
    }
    return '${account.name} › /';
  }

  String _menuParentPathFor(List<FolderTrailEntry> parentTrail) {
    if (parentTrail.isNotEmpty) {
      return [account.name, for (final t in parentTrail) t.name].join(' › ');
    }
    return account.name;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context);
    final gutter = libraryGutter(context);
    final rowGutter = libraryRowGutter(context);
    final scaler = MediaQuery.textScalerOf(context);
    final itemExtent = KMediaCard.extentOf(scaler);
    final liveKeys = ref.watch(cloudFoldersProvider(account.uid)).value;
    final folderCtrl = ref.read(
      folderBrowseControllerProvider(kind.name).notifier,
    );
    final folders = state.folders;
    final files = state.files;
    final fileItems = [for (final f in files) f.item];
    final listKey = 'cloud:folder-search:${account.uid}:${state.query}';
    // The strip above speaks for a limited list.
    final quiet =
        kind.entry.busyTexts != null && folderSearchBusy(state) != null;

    Widget scrollView = CustomScrollView(
      slivers: [
        sectionTitleSliver(switch (folderName) {
          final folder? => l10n.cloudSearchFolderTitle(folder),
          null => l10n.cloudSearchFoldersAndFiles,
        }, gutter),
        if (folders.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: rowGutter),
            sliver: SliverFixedExtentList(
              itemExtent: itemExtent,
              delegate: SliverChildBuilderDelegate((_, i) {
                final entry = folders[i];
                final fullTrail = folderCtrl.trailFor(entry.folder.id);
                final parentTrail = fullTrail != null && fullTrail.length > 1
                    ? fullTrail.sublist(0, fullTrail.length - 1)
                    : const <FolderTrailEntry>[];
                final parentIds = [for (final t in parentTrail) t.id];
                final cover = resolveFolderCover(entry, liveKeys, parentIds);
                final parentPath = _parentPathFor(parentTrail);
                final menuParentPath = _menuParentPathFor(parentTrail);
                final look = kind.entry.folderRow?.call(
                  context,
                  entry.folder.id,
                  entry.folder.name,
                );
                return FolderCloudRow(
                  key: ValueKey('search-folder:${entry.folder.id}'),
                  folder: entry.folder,
                  cover: cover,
                  trail: parentTrail,
                  subtitleOverride: parentPath,
                  look: look,
                  showLibraryLine: !kind.entry.rootIsLibrary,
                  onTap: () => onOpenFolder(entry.folder),
                  onMenu: ({required viaKeyboard}) => unawaited(
                    openCloudFolderMenu(
                      context,
                      kind: kind,
                      accountUid: account.uid,
                      accountName: account.name,
                      folder: entry.folder,
                      cover: cover,
                      trail: parentTrail,
                      parentPath: menuParentPath,
                      look: look,
                      viaKeyboard: viaKeyboard,
                    ),
                  ),
                );
              }, childCount: folders.length),
            ),
          ),
        if (files.isNotEmpty)
          SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: rowGutter),
            sliver: SliverFixedExtentList(
              itemExtent: itemExtent,
              delegate: SliverChildBuilderDelegate((_, i) {
                final file = files[i];
                return CloudSongRow(
                  key: ValueKey('search-file:${file.item.locator}'),
                  kind: kind,
                  accountUid: account.uid,
                  accountName: account.name,
                  listKey: listKey,
                  song: cloudSongForBrowsedFile(file),
                  showAlbum: false,
                  onPlay: () => unawaited(
                    playCloudSongs(
                      ProviderScope.containerOf(context, listen: false),
                      context,
                      accountUid: account.uid,
                      listKey: listKey,
                      items: fileItems,
                      startIndex: i,
                      playContext: PlayContext(
                        PlayContextKind.songs,
                        label: account.name,
                      ),
                    ),
                  ),
                );
              }, childCount: files.length),
            ),
          ),
        if (!state.isLocalFilter)
          SliverToBoxAdapter(
            child: CloudPagingFooter(
              loadingMore: state.loadingMore,
              hasMore: state.hasMore && !quiet,
              offline: state.loadMoreOffline,
              error: quiet ? null : state.loadMoreError,
              onRetry: onLoadMore,
              stalled: state.stalled,
              empty: state.isEmpty,
            ),
          ),
        if (state.serverError != null)
          SliverPadding(
            padding: EdgeInsets.all(gutter),
            sliver: SliverToBoxAdapter(
              child: KInlineNotice(
                icon: KIcons.cloudDismiss,
                title: l10n.cloudSearchNoAnswerTitle,
                message: l10n.cloudSearchNoAnswerMessage,
                actionLabel: l10n.onlineRetry,
                onAction: onRetry,
              ),
            ),
          ),
        const SelectionInsetSliver(),
      ],
    );

    if (!state.isLocalFilter) {
      scrollView = NearEndListener(
        stalled: state.stalled,
        onNearEnd: () {
          if (!state.loadMoreOffline && state.loadMoreError == null) {
            onLoadMore();
          }
        },
        child: scrollView,
      );
    }
    return scrollView;
  }
}

class _FolderSearchSkeleton extends StatelessWidget {
  const _FolderSearchSkeleton();

  @override
  Widget build(BuildContext context) {
    final gutter = libraryGutter(context);
    return Semantics(
      container: true,
      label: AppLocalizations.of(context).onlineLoading,
      child: ExcludeSemantics(
        child: SingleChildScrollView(
          physics: const NeverScrollableScrollPhysics(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.symmetric(horizontal: gutter),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: KLayout.minTarget,
                  ),
                  child: const SkeletonTitleBar(fontSize: 16),
                ),
              ),
              KMediaCardSkeletonList(
                rowCount: 6,
                horizontalPadding: libraryRowGutter(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
