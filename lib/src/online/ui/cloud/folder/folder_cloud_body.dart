import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../library/state/cloud/browse/folder_browse_controller.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../library/ui/selection/selection_inset.dart';
import '../../../../media/domain/play_context.dart';
import '../../../../storage/domain/cloud/cloud_folder.dart';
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
import 'folder_search_results.dart';

/// Shared content body for folder-capable cloud kinds (e.g. WebDAV).
///
/// Opens directly at the viewed account's root, renders [FolderRootRow] at the
/// root and [KFolderHeader] (mobile) / [KBreadcrumb] (desktop) at deeper
/// levels, lists folders before audio files, paginates via `nextPageToken`,
/// handles pull-to-refresh / F5 / system Back, scrolls back to the folder just
/// left when stepping up, and switches to [FolderSearchResults] while
/// searching.
class FolderCloudBody extends ConsumerStatefulWidget {
  const FolderCloudBody({
    super.key,
    required this.kind,
    required this.account,
    required this.query,
    required this.onClearSearch,
  });

  final CloudKind kind;
  final CloudAccountView account;
  final String query;
  final VoidCallback onClearSearch;

  @override
  ConsumerState<FolderCloudBody> createState() => _FolderCloudBodyState();
}

class _FolderCloudBodyState extends ConsumerState<FolderCloudBody>
    with SingleTickerProviderStateMixin {
  final _scroll = ScrollController();
  final _breadcrumbAnchor = GlobalKey();
  late final AnimationController _revealController = AnimationController(
    vsync: this,
  );
  CurvedAnimation? _revealCurve;
  String? _revealFolderId;
  String? _pendingRevealId;
  int? _pendingRevealDepth;
  bool _hasLoadedOnce = false;

  Animation<double> get _revealStrength =>
      ReverseAnimation(_revealCurve ?? _revealController);

  @override
  void didUpdateWidget(FolderCloudBody old) {
    super.didUpdateWidget(old);
    if (old.account.uid != widget.account.uid) {
      _hasLoadedOnce = false;
      _stopReveal();
      _pendingRevealId = null;
      _pendingRevealDepth = null;
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
  }

  @override
  void dispose() {
    _revealCurve?.dispose();
    _revealController.dispose();
    _scroll.dispose();
    super.dispose();
  }

  FolderBrowseController get _controller =>
      ref.read(folderBrowseControllerProvider(widget.kind.name).notifier);

  void _stopReveal() {
    _revealFolderId = null;
    _revealController.stop();
  }

  void _openFolder(CloudFolder folder) {
    _stopReveal();
    _pendingRevealId = null;
    _pendingRevealDepth = null;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_controller.open(folder));
  }

  void _openFromSearch(CloudFolder folder) {
    _stopReveal();
    _pendingRevealId = null;
    _pendingRevealDepth = null;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_controller.openFromSearch(folder));
    widget.onClearSearch();
  }

  void _goBack(FolderBrowseState state) {
    if (!state.canGoBack) return;
    _pendingRevealId = state.trail.last.id;
    _pendingRevealDepth = state.trail.length - 1;
    unawaited(_controller.back());
  }

  void _jumpTo(FolderBrowseState state, int depth) {
    if (depth < 0 || depth >= state.trail.length) return;
    _pendingRevealId = state.trail[depth].id;
    _pendingRevealDepth = depth;
    unawaited(_controller.jumpTo(depth));
  }

  Future<void> _refresh() => _controller.refresh();

  void _loadMore() => unawaited(_controller.loadMore());

  void _maybeTriggerReveal(FolderBrowseState state) {
    final targetId = _pendingRevealId;
    final targetDepth = _pendingRevealDepth;
    if (targetId == null || targetDepth == null) return;
    if (state.loading || state.trail.length != targetDepth) return;
    _pendingRevealId = null;
    _pendingRevealDepth = null;
    final index = state.folders.indexWhere((f) => f.folder.id == targetId);
    if (index < 0) return;

    final reduce = MediaQuery.disableAnimationsOf(context);
    _revealCurve?.dispose();
    _revealController.duration = reduce
        ? KMotion.revealHold
        : KMotion.revealFlash;
    _revealCurve = CurvedAnimation(
      parent: _revealController,
      curve: reduce ? const Threshold(1) : KMotion.revealFlashCurve,
    );
    _revealFolderId = targetId;
    unawaited(_revealController.forward(from: 0));

    final scaler = MediaQuery.textScalerOf(context);
    final itemExtent = KMediaCard.extentOf(scaler);
    SchedulerBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final pos = _scroll.position;
      final top = index * itemExtent;
      final bottom = top + itemExtent;
      if (top >= pos.pixels && bottom <= pos.pixels + pos.viewportDimension) {
        return;
      }
      final offset = (top - pos.viewportDimension / 3).clamp(
        0.0,
        pos.maxScrollExtent,
      );
      _scroll.jumpTo(offset);
    });
  }

  Future<void> _showGoToFolder(
    BuildContext context,
    FolderBrowseState state, {
    List<int>? indices,
    GlobalKey? anchor,
  }) async {
    final l10n = AppLocalizations.of(context);
    final all = <({String label, IconData icon})>[
      (label: widget.account.name, icon: widget.kind.icon),
      for (final entry in state.trail)
        (label: entry.name, icon: KIcons.folders),
    ];
    final shown = indices ?? [for (var i = 0; i < all.length; i++) i];
    final selectedDepth = all.length - 1;
    final chosen = await showSelectionPicker<int>(
      context,
      anchor: anchor,
      title: Text(l10n.libraryGoToFolder),
      selected: selectedDepth,
      options: [
        for (final depth in shown)
          SelectionOption(
            value: depth,
            leading: Icon(all[depth].icon),
            title: Padding(
              padding: EdgeInsetsDirectional.only(start: KSpace.x4 * depth),
              child: Text(all[depth].label),
            ),
          ),
      ],
    );
    if (chosen == null || chosen == selectedDepth || !mounted) return;
    _jumpTo(state, chosen);
  }

  @override
  Widget build(BuildContext context) {
    final kind = widget.kind;
    final account = widget.account;
    final browseProvider = folderBrowseControllerProvider(kind.name);
    // Keep the folder browse controller alive while searching so clearing the
    // query returns immediately to the open folder and walked trail.
    final state = ref.watch(browseProvider);
    if (!state.loading && state.accountUid == account.uid) {
      _hasLoadedOnce = true;
    }
    if (widget.query.trim().isNotEmpty) {
      return FolderSearchResults(
        kind: kind,
        account: account,
        query: widget.query,
        onOpenFolder: _openFromSearch,
      );
    }

    _maybeTriggerReveal(state);

    final liveKeys = ref.watch(cloudFoldersProvider(account.uid)).value;
    final isInitialRootLoad =
        state.loading &&
        state.trail.isEmpty &&
        state.folders.isEmpty &&
        state.files.isEmpty &&
        !_hasLoadedOnce;

    return PopScope(
      canPop: !state.canGoBack,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && state.canGoBack) {
          _goBack(state);
        }
      },
      child: RefreshKeys(
        onRefresh: () => unawaited(_refresh()),
        child: isInitialRootLoad
            ? const _FolderInitialSkeleton()
            : _buildContent(context, state, liveKeys),
      ),
    );
  }

  Widget _buildContent(
    BuildContext context,
    FolderBrowseState state,
    Set<String>? liveKeys,
  ) {
    final kind = widget.kind;
    final account = widget.account;
    final empty = state.folders.isEmpty && state.files.isEmpty;

    if (empty && !state.loading) {
      if (state.offline) {
        return CloudOfflineView(onRetry: () => unawaited(_refresh()));
      }
      if (state.error?.kind == SourceErrorKind.authFailed) {
        return CloudNeedsLoginView(
          accountName: account.name,
          onSignIn: () => openCloudAccountPage(context, kind.name, account.uid),
        );
      }
      if (state.error?.kind == SourceErrorKind.rateLimited) {
        return Align(
          alignment: Alignment.topCenter,
          child: CloudServerBusyNotice(
            kind: kind,
            accountName: account.name,
            onRetry: () => unawaited(_refresh()),
          ),
        );
      }
      if (state.error != null && state.trail.isEmpty) {
        return CloudUnreachableView(
          accountName: account.name,
          onRetry: () => unawaited(_refresh()),
        );
      }
    }

    final header = _header(context, state);
    if (state.loading && empty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(
            child: Semantics(
              liveRegion: true,
              label: AppLocalizations.of(context).cloudFolderLoading,
              child: const Center(
                child: SizedBox.square(
                  dimension: KSpace.x6,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            ),
          ),
        ],
      );
    }

    if (state.error != null && empty) {
      final l10n = AppLocalizations.of(context);
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(
            child: Semantics(
              liveRegion: true,
              child: KEmpty(
                aboveDock: true,
                icon: KIcons.serverUnreachable,
                title: l10n.cloudLoadError,
                message: l10n.cloudFolderLoadErrorDetail(account.name),
                actions: [
                  KErrorAction(
                    label: l10n.onlineRetry,
                    onPressed: () => unawaited(_refresh()),
                  ),
                ],
              ),
            ),
          ),
        ],
      );
    }

    if (empty) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(
            child: KEmpty(
              aboveDock: true,
              icon: KIcons.folders,
              message: AppLocalizations.of(context).cloudFolderEmpty,
            ),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        header,
        Expanded(child: _entriesList(context, state, liveKeys)),
      ],
    );
  }

  Widget _header(BuildContext context, FolderBrowseState state) {
    final account = widget.account;
    if (state.trail.isEmpty) {
      return FolderRootRow(accountName: account.name);
    }
    final l10n = AppLocalizations.of(context);
    final mobile = FormFactor.of(context) == FormFactor.mobile;
    if (mobile) {
      final parents = <String>[
        account.name,
        for (var i = 0; i < state.trail.length - 1; i++) state.trail[i].name,
      ];
      final title = state.trail.last.name;
      return Padding(
        padding: const EdgeInsets.only(bottom: KSpace.x2),
        child: KFolderHeader(
          title: title,
          parentPath: parents.join(' › '),
          kind: KFolderKind.folder,
          onUp: () => _goBack(state),
          onJump: () => unawaited(_showGoToFolder(context, state)),
          semanticLabel: l10n.libraryFolderHeaderLabel(
            title,
            parents.join(', '),
          ),
          upHint: l10n.libraryFolderHeaderUpHint,
          jumpLabel: l10n.libraryGoToFolder,
        ),
      );
    }

    final segments = <KBreadcrumbSegment>[
      KBreadcrumbSegment(label: account.name, onTap: () => _jumpTo(state, 0)),
      for (var i = 0; i < state.trail.length; i++)
        KBreadcrumbSegment(
          label: state.trail[i].name,
          onTap: i == state.trail.length - 1
              ? null
              : () => _jumpTo(state, i + 1),
        ),
    ];
    return Padding(
      padding: EdgeInsets.fromLTRB(
        libraryGutter(context),
        0,
        libraryGutter(context),
        KSpace.x2,
      ),
      child: KeyedSubtree(
        key: _breadcrumbAnchor,
        child: KBreadcrumb(
          segments: segments,
          hiddenTooltip: l10n.libraryFoldersHidden,
          onShowHidden: (hidden) {
            final indices = <int>[
              for (final seg in hidden) segments.indexOf(seg),
              segments.length - 1,
            ];
            unawaited(
              _showGoToFolder(
                context,
                state,
                indices: indices,
                anchor: _breadcrumbAnchor,
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _entriesList(
    BuildContext context,
    FolderBrowseState state,
    Set<String>? liveKeys,
  ) {
    final kind = widget.kind;
    final account = widget.account;
    final rowGutter = libraryRowGutter(context);
    final scaler = MediaQuery.textScalerOf(context);
    final itemExtent = KMediaCard.extentOf(scaler);
    final folders = state.folders;
    final files = state.files;
    final fileItems = [for (final f in files) f.item];
    final trailIds = state.trailIds;
    final currentLabel = state.trail.isEmpty
        ? account.name
        : state.trail.last.name;
    final listKey =
        'cloud:folder:${account.uid}:${state.currentFolderId ?? ''}';

    return RefreshIndicator(
      onRefresh: _refresh,
      child: NearEndListener(
        onNearEnd: () {
          if (!state.offline && state.error == null) _loadMore();
        },
        child: CustomScrollView(
          controller: _scroll,
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (folders.isNotEmpty)
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: rowGutter),
                sliver: SliverFixedExtentList(
                  itemExtent: itemExtent,
                  delegate: SliverChildBuilderDelegate((_, i) {
                    final entry = folders[i];
                    final cover = resolveFolderCover(entry, liveKeys, trailIds);
                    final revealed = entry.folder.id == _revealFolderId;
                    return FolderCloudRow(
                      key: ValueKey('folder:${entry.folder.id}'),
                      folder: entry.folder,
                      cover: cover,
                      trail: state.trail,
                      revealStrength: revealed ? _revealStrength : null,
                      onTap: () => _openFolder(entry.folder),
                      onMenu: ({required viaKeyboard}) => unawaited(
                        openCloudFolderMenu(
                          context,
                          accountUid: account.uid,
                          accountName: account.name,
                          folder: entry.folder,
                          cover: cover,
                          trail: state.trail,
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
                      key: ValueKey('file:${file.item.locator}'),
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
                            PlayContextKind.folder,
                            ref:
                                '${account.uid}:${state.currentFolderId ?? ''}',
                            label: currentLabel,
                          ),
                        ),
                      ),
                    );
                  }, childCount: files.length),
                ),
              ),
            SliverToBoxAdapter(
              child: CloudPagingFooter(
                loadingMore: state.loadingMore,
                hasMore: state.hasMore,
                offline: state.offline,
                error: state.error,
                onRetry: _loadMore,
              ),
            ),
            const SelectionInsetSliver(),
          ],
        ),
      ),
    );
  }
}

class _FolderInitialSkeleton extends StatelessWidget {
  const _FolderInitialSkeleton();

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
                padding: EdgeInsets.fromLTRB(gutter, 0, gutter, KSpace.x2),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(
                    minHeight: KLayout.minTargetDesktop,
                  ),
                  child: const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SkeletonTitleBar(fontSize: 16),
                  ),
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
