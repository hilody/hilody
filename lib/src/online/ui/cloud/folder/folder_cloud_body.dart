import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_ui/hilody_ui.dart';
import 'package:logging/logging.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../../l10n/gen/app_localizations.dart';
import '../../../../extension/state/registry_entries.dart' show FolderInsert;
import '../../../../library/state/cloud/browse/folder_browse_controller.dart';
import '../../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../../../library/ui/browse/library_list_scaffold.dart';
import '../../../../library/ui/selection/selection_inset.dart';
import '../../../../media/domain/play_context.dart';
import '../../source/refresh_keys.dart';
import '../../states/near_end_listener.dart';
import '../../states/online_clock.dart';
import '../../states/skeleton_title_bar.dart';
import '../cloud_kinds.dart';
import '../cloud_routes.dart';
import '../library/cloud_play.dart';
import '../library/cloud_song_row.dart';
import '../library/library_card_grid.dart' show CloudPagingFooter;
import '../page/cloud_lock_gate.dart';
import '../page/cloud_page_states.dart';
import 'folder_cloud_menu.dart';
import 'folder_cloud_row.dart';
import 'folder_insert_layout.dart';
import 'folder_search_results.dart';

final _log = Logger('cloud.folder_inserts');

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
    this.busyNoticeShown = false,
  });

  final CloudKind kind;
  final CloudAccountView account;
  final String query;
  final VoidCallback onClearSearch;
  final bool busyNoticeShown;

  @override
  ConsumerState<FolderCloudBody> createState() => _FolderCloudBodyState();
}

class _FolderCloudBodyState extends ConsumerState<FolderCloudBody> {
  final _scroll = ScrollController();
  final _breadcrumbAnchor = GlobalKey();
  final _folderTarget = KFastScrollTargetController();
  String? _pendingRevealId;
  int? _pendingRevealDepth;
  KFastScrollReveal? _activeReveal;
  int _revealNonce = 0;
  bool _hasLoadedOnce = false;
  bool _reloading = false;
  bool _reloadAgain = false;

  /// The source answered that the open folder has no rows of its own. Kept
  /// while the source is locked and not asked.
  bool _noRows = false;

  /// The failure on screen and when its pause ends. Kept here because a search
  /// or a scan that changes state draws the strip anew, and a new strip must
  /// not count from the start.
  SourceError? _failure;
  DateTime? _pauseEnds;

  void _trackPause(SourceError? error) {
    if (identical(error, _failure)) return;
    _failure = error;
    final pause = error?.retryAfter;
    _pauseEnds = pause == null
        ? null
        : ref.read(onlineClockProvider)().add(pause);
  }

  Duration? get _pauseLeft {
    final pause = _failure?.retryAfter;
    final ends = _pauseEnds;
    if (pause == null || ends == null) return pause;
    final left = ends.difference(ref.read(onlineClockProvider)());
    // The clock of the device may have been set back.
    return left > pause ? pause : left;
  }

  void _clearReveal() {
    _pendingRevealId = null;
    _pendingRevealDepth = null;
    _activeReveal = null;
  }

  @override
  void didUpdateWidget(FolderCloudBody old) {
    super.didUpdateWidget(old);
    if (old.account.uid != widget.account.uid) {
      _hasLoadedOnce = false;
      _clearReveal();
      if (_scroll.hasClients) _scroll.jumpTo(0);
    } else if (widget.query.trim().isNotEmpty) {
      _clearReveal();
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  FolderBrowseController get _controller =>
      ref.read(folderBrowseControllerProvider(widget.kind.name).notifier);

  void _openFolder(CloudFolder folder) {
    _clearReveal();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_controller.open(folder));
  }

  void _openFromSearch(CloudFolder folder) {
    _clearReveal();
    if (_scroll.hasClients) _scroll.jumpTo(0);
    unawaited(_controller.openFromSearch(folder));
    widget.onClearSearch();
  }

  void _goBack(FolderBrowseState state) {
    if (!state.canGoBack) return;
    _pendingRevealId = state.trail.last.id;
    _pendingRevealDepth = state.trail.length - 1;
    _activeReveal = null;
    unawaited(_controller.back());
  }

  void _jumpTo(FolderBrowseState state, int depth) {
    if (depth < 0 || depth >= state.trail.length) return;
    _pendingRevealId = state.trail[depth].id;
    _pendingRevealDepth = depth;
    _activeReveal = null;
    unawaited(_controller.jumpTo(depth));
  }

  Future<void> _refresh() => _controller.refresh();

  /// After a change of the Library, for a root that lists it. Folders that come
  /// one after another during a read take one more read, not one each. Below
  /// the root there is nothing to do: going back reads it.
  Future<void> _reloadRoot() async {
    _reloadAgain = true;
    if (_reloading) return;
    _reloading = true;
    try {
      while (_reloadAgain && mounted) {
        _reloadAgain = false;
        final state = ref.read(
          folderBrowseControllerProvider(widget.kind.name),
        );
        if (state.trail.isEmpty) await _controller.reload();
      }
    } finally {
      _reloading = false;
    }
  }

  void _loadMore() => unawaited(_controller.loadMore());

  /// What a limited list does once its pause is over, and on the button.
  void _readOn() {
    final state = ref.read(folderBrowseControllerProvider(widget.kind.name));
    state.hasMore ? _loadMore() : unawaited(_refresh());
  }

  /// By itself it never re-reads a complete list under a user who scrolled: the
  /// first page would replace it and lose the place. The button still does.
  void _readOnAlone() {
    final state = ref.read(folderBrowseControllerProvider(widget.kind.name));
    if (!state.hasMore && _scroll.hasClients && _scroll.offset > 0) return;
    _readOn();
  }

  void _onBrowseStateChanged(FolderBrowseState? prev, FolderBrowseState next) {
    if (!next.loading && next.accountUid == widget.account.uid) {
      _hasLoadedOnce = true;
    }
    if (prev != null && prev.loading && !next.loading) _keepPlace(prev, next);
    final targetId = _pendingRevealId;
    final targetDepth = _pendingRevealDepth;
    if (targetId == null || targetDepth == null) return;
    if (next.loading ||
        next.accountUid != widget.account.uid ||
        next.trail.length != targetDepth) {
      return;
    }
    _pendingRevealId = null;
    _pendingRevealDepth = null;
    final index = next.folders.indexWhere((f) => f.folder.id == targetId);
    if (index < 0) return;
    setState(() {
      _activeReveal = KFastScrollReveal(index, id: (targetId, ++_revealNonce));
    });
  }

  /// Songs a scan put above the one in view must not move it. At the top they
  /// show.
  void _keepPlace(FolderBrowseState prev, FolderBrowseState next) {
    if (prev.currentFolderId != next.currentFolderId ||
        prev.files.isEmpty ||
        prev.folders.isNotEmpty ||
        !_scroll.hasClients ||
        _scroll.offset <= 0 ||
        !_controller.listsFromLibrary) {
      return;
    }
    final extent = KMediaCard.extentOf(MediaQuery.textScalerOf(context));
    final at = (_scroll.offset / extent).floor().clamp(
      0,
      prev.files.length - 1,
    );
    final locator = prev.files[at].item.locator;
    final now = next.files.indexWhere((f) => f.item.locator == locator);
    // shortcut: the source's own rows between songs are not counted; count
    // their height too if such rows ever come with a scan.
    if (now >= 0 && now != at) {
      _scroll.jumpTo(_scroll.offset + (now - at) * extent);
    }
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
    ref.listen<FolderBrowseState>(browseProvider, _onBrowseStateChanged);
    if (kind.entry.rootIsLibrary) {
      ref.listen(cloudFoldersProvider(account.uid), (prev, next) {
        final before = prev?.value;
        final after = next.value;
        if (before == null || after == null || setEquals(before, after)) return;
        unawaited(_reloadRoot());
      });
      // The songs a scan listed show in an open list from the Library.
      ref.listen(cloudStatusProvider(account.uid), (prev, next) {
        bool listing(CloudSyncStatus? status) =>
            status?.phase == SyncPhase.checking ||
            status?.phase == SyncPhase.listing;
        if (listing(prev?.value) &&
            !listing(next.value) &&
            _controller.listsFromLibrary) {
          unawaited(_controller.reload());
        }
      });
    }
    // Keep the folder browse controller alive while searching so clearing the
    // query returns immediately to the open folder and walked trail.
    final state = ref.watch(browseProvider);
    _trackPause(state.error);
    if (widget.query.trim().isNotEmpty) {
      return FolderSearchResults(
        kind: kind,
        account: account,
        query: widget.query,
        onOpenFolder: _openFromSearch,
        busyNoticeShown: widget.busyNoticeShown,
      );
    }

    final liveKeys = ref.watch(cloudFoldersProvider(account.uid)).value;
    final hasLoadedOnce =
        _hasLoadedOnce || (!state.loading && state.accountUid == account.uid);
    final isInitialRootLoad =
        state.loading &&
        state.trail.isEmpty &&
        state.folders.isEmpty &&
        state.files.isEmpty &&
        !hasLoadedOnce;

    final empty = state.folders.isEmpty && state.files.isEmpty;
    final emptyBusy =
        empty &&
        !state.hasMore &&
        !state.loading &&
        state.error?.kind == SourceErrorKind.rateLimited;
    final ownBusy = kind.entry.busyTexts != null;
    final listBusy =
        ownBusy && state.error?.kind == SourceErrorKind.rateLimited;

    // Hidden under the locked view, this page must leave Back alone.
    final canStepUp =
        state.canGoBack && !watchCloudLocked(ref, widget.kind.name);
    return PopScope(
      canPop: !canStepUp,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && canStepUp) {
          _goBack(state);
        }
      },
      child: CloudBusyAutoReloader(
        busy: emptyBusy || listBusy,
        // With its own words the strip also stands over kept rows, so only a
        // load that succeeded ends the episode.
        hasContent: ownBusy
            ? state.error == null && !state.loading && !state.loadingMore
            : !empty,
        retryAfter: ownBusy ? _pauseLeft : state.error?.retryAfter,
        capped: !ownBusy,
        scopeKey: (account.uid, state.currentFolderId),
        onReload: ownBusy ? _readOnAlone : () => unawaited(_refresh()),
        child: RefreshKeys(
          onRefresh: () => unawaited(_refresh()),
          child: isInitialRootLoad
              ? const _FolderInitialSkeleton()
              : _buildContent(context, state, liveKeys),
        ),
      ),
    );
  }

  /// The source's own rows by the number of songs above them; null for a
  /// source or a folder without any, whose list then keeps its fixed extent.
  /// Empty = none now: a row that comes later must not swap the list, which
  /// would move the songs in view and lay out every one above them.
  Map<int, List<FolderInsert>>? _inserts(FolderBrowseState state) {
    final ask = widget.kind.entry.folderInserts;
    if (ask == null) return null;
    final shown = <int, List<FolderInsert>>{};
    final uid = widget.account.uid;
    if (state.accountUid != uid || watchCloudLocked(ref, widget.kind.name)) {
      return _noRows ? null : shown;
    }
    try {
      final folderId = state.currentFolderId ?? '';
      final rows = ask(ref, uid: uid, folderId: folderId);
      _noRows = rows == null;
      if (rows == null) return null;
      for (final insert in rows) {
        final at = insert.beforeSong;
        // The place after the last song read waits for the next page, so a
        // row never moves from one song to another. The top row does not: a
        // folder may have many pages without a song.
        final waits = at > 0 && at == state.files.length && state.hasMore;
        if (waits) continue;
        (shown[at] ??= []).add(insert);
      }
    } catch (e) {
      _log.warning('folder inserts failed: ${e.runtimeType}');
      return {};
    }
    return shown;
  }

  List<Widget> _insertRows(List<FolderInsert>? inserts) => [
    for (final insert in inserts ?? const <FolderInsert>[])
      KeyedSubtree(
        key: insert.key,
        child: FiniteRow(
          child: Builder(
            builder: (context) {
              try {
                return insert.builder(context);
              } catch (e) {
                _log.warning('folder insert failed: ${e.runtimeType}');
                return const SizedBox.shrink();
              }
            },
          ),
        ),
      ),
  ];

  Widget _buildContent(
    BuildContext context,
    FolderBrowseState state,
    Set<String>? liveKeys,
  ) {
    final kind = widget.kind;
    final account = widget.account;
    final empty = state.folders.isEmpty && state.files.isEmpty;
    final isBusy = state.error?.kind == SourceErrorKind.rateLimited;
    final isRefreshBusy = isBusy && !state.loadMoreFailed;
    final CloudListBusy? listBusy = isBusy && kind.entry.busyTexts != null
        ? (error: state.error!, ends: _pauseEnds, onRetry: _readOn)
        : null;

    if (empty && !state.hasMore && !state.loading) {
      if (state.offline) {
        return CloudOfflineView(onRetry: () => unawaited(_refresh()));
      }
      if (state.error?.kind == SourceErrorKind.authFailed) {
        return CloudNeedsLoginView(
          kind: kind,
          accountName: account.name,
          onSignIn: () => openCloudAccountPage(context, kind.name, account.uid),
        );
      }
      if (isBusy) {
        if (widget.busyNoticeShown && listBusy == null) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _header(context, state),
              Expanded(
                child: CloudServerBusyView(
                  kind: kind,
                  accountName: account.name,
                  onRefresh: _refresh,
                  showNotice: false,
                ),
              ),
            ],
          );
        }
        final view = CloudServerBusyView(
          kind: kind,
          accountName: account.name,
          onRefresh: _refresh,
          list: listBusy,
        );
        // The page left its own strip out: keep the header it would sit over.
        if (!widget.busyNoticeShown) return view;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(context, state),
            Expanded(child: view),
          ],
        );
      }
      if (state.error != null &&
          (state.trail.isEmpty || state.error!.loginStoreUnavailable)) {
        return CloudUnreachableView(
          kind: kind,
          accountName: account.name,
          error: state.error,
          onRetry: () => unawaited(_refresh()),
          onSignInAgain: () => signInCloudAccountAgain(context, kind, account),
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
            child: Center(
              child: KFolderPickerLoading.spinner(
                semanticLabel: AppLocalizations.of(context).cloudFolderLoading,
              ),
            ),
          ),
        ],
      );
    }

    if (state.error != null && empty && !state.hasMore) {
      final l10n = AppLocalizations.of(context);
      final own = state.trail.isEmpty
          ? null
          : kind.entry.folderErrorText?.call(
              context,
              uid: account.uid,
              folderId: state.currentFolderId!,
              error: state.error!,
            );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(
            child: KEmpty(
              announce: true,
              aboveDock: true,
              icon: KIcons.serverUnreachable,
              title: own?.title ?? l10n.cloudLoadError,
              message:
                  own?.message ?? l10n.cloudFolderLoadErrorDetail(account.name),
              actions: [
                KErrorAction(
                  label: l10n.onlineRetry,
                  onPressed: () => unawaited(_refresh()),
                ),
              ],
            ),
          ),
        ],
      );
    }

    if (empty && !state.hasMore) {
      final own = kind.entry.rootEmpty;
      if (own != null && state.trail.isEmpty) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            header,
            Expanded(
              child: Builder(builder: (context) => own(context, account.uid)),
            ),
          ],
        );
      }
      final rows = _insertRows(_inserts(state)?[0]);
      final words = state.trail.isEmpty
          ? null
          : kind.entry.folderEmptyText?.call(context);
      final nothing = KEmpty(
        aboveDock: rows.isEmpty,
        icon: KIcons.folders,
        title: words?.title,
        message:
            words?.message ?? AppLocalizations.of(context).cloudFolderEmpty,
      );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          Expanded(
            child: rows.isEmpty
                ? nothing
                : CustomScrollView(
                    slivers: [
                      SliverToBoxAdapter(child: nothing),
                      SliverPadding(
                        padding: EdgeInsets.symmetric(
                          horizontal: libraryRowGutter(context),
                        ),
                        sliver: SliverList.list(children: rows),
                      ),
                      const SelectionInsetSliver(),
                    ],
                  ),
          ),
        ],
      );
    }

    final list = _entriesList(context, state, liveKeys);
    if (kind.entry.busyTexts != null) {
      return KStripOverList(
        strip: listBusy == null
            ? null
            : CloudServerBusyNotice(
                kind: kind,
                accountName: account.name,
                list: listBusy,
              ),
        header: header,
        list: list,
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (isRefreshBusy && !widget.busyNoticeShown)
          CloudServerBusyNotice(kind: kind, accountName: account.name),
        header,
        Expanded(child: list),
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

    final l10n = AppLocalizations.of(context);
    // The strip above speaks for the whole list, so the footer stays quiet.
    final quiet =
        state.error?.kind == SourceErrorKind.rateLimited &&
        (!state.loadMoreFailed || kind.entry.busyTexts != null);
    if (folders.isEmpty) {
      _folderTarget.itemCount = 0;
    }
    final inserts = _inserts(state);

    Widget songRow(int i) {
      final file = files[i];
      return CloudSongRow(
        key: ValueKey('file:${file.item.locator}'),
        kind: kind,
        accountUid: account.uid,
        accountName: account.name,
        listKey: listKey,
        song: cloudSongForBrowsedFile(file),
        // A cover read while the page is open is looked up again.
        localCoverKey: file.coverKey,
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
              ref: '${account.uid}:${state.currentFolderId ?? ''}',
              label: currentLabel,
            ),
          ),
        ),
      );
    }

    return KFastScroller(
      key: ValueKey('folder-scroller:${account.uid}'),
      controller: _scroll,
      targets: [_folderTarget],
      semanticLabel: l10n.libraryFastScrollLabel,
      enabled: false,
      reveal: folders.isEmpty ? null : _activeReveal,
      child: RefreshIndicator(
        onRefresh: _refresh,
        child: NearEndListener(
          stalled: state.stalled,
          onNearEnd: () {
            if (!state.offline && state.error == null) _loadMore();
          },
          child: CustomScrollView(
            controller: _scroll,
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              if (kind.entry.rootTop case final top? when state.trail.isEmpty)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: rowGutter),
                  sliver: SliverList.list(
                    children: _insertRows([
                      FolderInsert(
                        beforeSong: 0,
                        key: const ValueKey('root-top'),
                        builder: (context) => top(context, account.uid),
                      ),
                    ]),
                  ),
                ),
              if (folders.isNotEmpty)
                KFastScrollTarget(
                  controller: _folderTarget,
                  itemCount: folders.length,
                  itemExtent: itemExtent,
                  sliver: SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: rowGutter),
                    sliver: SliverFixedExtentList(
                      itemExtent: itemExtent,
                      delegate: SliverChildBuilderDelegate((_, i) {
                        final entry = folders[i];
                        final cover = resolveFolderCover(
                          entry,
                          liveKeys,
                          trailIds,
                        );
                        // Below the root the folders are not Library ones.
                        final look = state.trail.isEmpty
                            ? kind.entry.folderRow?.call(
                                context,
                                entry.folder.id,
                                entry.folder.name,
                              )
                            : null;
                        return FolderCloudRow(
                          key: ValueKey('folder:${entry.folder.id}'),
                          folder: entry.folder,
                          cover: cover,
                          trail: state.trail,
                          look: look,
                          showLibraryLine: !kind.entry.rootIsLibrary,
                          onTap: () => _openFolder(entry.folder),
                          onMenu: ({required viaKeyboard}) => unawaited(
                            openCloudFolderMenu(
                              context,
                              kind: kind,
                              accountUid: account.uid,
                              accountName: account.name,
                              folder: entry.folder,
                              cover: cover,
                              trail: state.trail,
                              look: look,
                              viaKeyboard: viaKeyboard,
                            ),
                          ),
                        );
                      }, childCount: folders.length),
                    ),
                  ),
                ),
              if (files.isNotEmpty)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: rowGutter),
                  sliver: inserts == null
                      ? SliverFixedExtentList(
                          itemExtent: itemExtent,
                          delegate: SliverChildBuilderDelegate(
                            (_, i) => songRow(i),
                            childCount: files.length,
                          ),
                        )
                      // The source's rows have their own height, and live in
                      // the item of the song they sit beside, so rows coming
                      // and going move no song to another index.
                      // shortcut: no fixed extent for a folder that may have
                      // such rows; a jump far down lays out the songs on the
                      // way.
                      : SteadySliverList.builder(
                          itemCount: files.length,
                          itemBuilder: (_, i) => Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              ..._insertRows(inserts[i]),
                              SizedBox(
                                key: ValueKey(files[i].item.locator),
                                height: itemExtent,
                                child: songRow(i),
                              ),
                              if (i == files.length - 1)
                                ..._insertRows(inserts[files.length]),
                            ],
                          ),
                        ),
                )
              else if (inserts?[0] case final rows?)
                SliverPadding(
                  padding: EdgeInsets.symmetric(horizontal: rowGutter),
                  sliver: SliverList.list(children: _insertRows(rows)),
                ),
              SliverToBoxAdapter(
                child: CloudPagingFooter(
                  loadingMore: state.loadingMore,
                  hasMore: state.hasMore && !quiet,
                  offline: state.offline,
                  error: quiet ? null : state.error,
                  // Rows kept from before a failed refresh may have no next
                  // page: then the retry reads the folder again.
                  onRetry: _readOn,
                  stalled: state.stalled,
                  empty: folders.isEmpty && files.isEmpty,
                ),
              ),
              const SelectionInsetSliver(),
            ],
          ),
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
