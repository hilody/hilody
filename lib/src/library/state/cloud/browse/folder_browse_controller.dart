import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:logging/logging.dart';

import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../data/cloud/browse/folder_browse_service.dart';
import '../../../domain/cloud/browse/browse_result.dart';
import '../../browse/song_list_providers.dart'
    show browseRefreshIntervalProvider;
import 'cloud_browse_lookup.dart';
import 'cloud_browse_services.dart';
import '../cloud_accounts_providers.dart';
import '../cloud_sync_controller.dart' show SyncPhase;
import 'cloud_search_controller.dart';
import 'folder_session_entries.dart';
import 'viewed_cloud_account.dart';

export 'folder_session_entries.dart' show FolderTrailEntry;

final _log = Logger('cloud.folder');

/// Whether [error] may pass by itself, so what is on screen stays under it. A
/// refused or unreadable sign-in and a folder that is gone do not.
bool keepsRowsOn(SourceError error) =>
    !error.loginStoreUnavailable &&
    switch (error.kind) {
      SourceErrorKind.unreachable ||
      SourceErrorKind.timeout ||
      SourceErrorKind.offline ||
      SourceErrorKind.rateLimited ||
      SourceErrorKind.protocol => true,
      _ => false,
    };

/// State of the folder browser for one cloud kind's viewed account.
final class FolderBrowseState {
  const FolderBrowseState({
    this.accountUid,
    this.trail = const [],
    this.folders = const [],
    this.files = const [],
    this.nextPageToken,
    this.loading = false,
    this.loadingMore = false,
    this.offline = false,
    this.error,
    this.loadMoreFailed = false,
    this.stalled = false,
  });

  final String? accountUid;
  final List<FolderTrailEntry> trail;
  final List<BrowsedFolder> folders;
  final List<BrowsedFile> files;
  final String? nextPageToken;
  final bool loading;
  final bool loadingMore;
  final bool offline;
  final SourceError? error;
  final bool loadMoreFailed;

  /// The load stopped at [maxEmptyPages]; only the user goes on.
  final bool stalled;

  String? get currentFolderId => trail.isEmpty ? null : trail.last.id;
  List<String> get trailIds => [for (final entry in trail) entry.id];
  bool get canGoBack => trail.isNotEmpty;
  bool get hasMore => nextPageToken != null;
}

/// Auto-disposed controller for navigating a folder-capable cloud account.
///
/// Opens the viewed account's root directly, maintains the walked trail
/// (opaque ids and display names), paginates with `nextPageToken`, records
/// listed entries per parent for local session search, and cancels in-flight
/// requests on navigation, account switch, or dispose.
final class FolderBrowseController extends Notifier<FolderBrowseState> {
  FolderBrowseController(this.kind);

  final String kind;

  CancelToken? _activeCancel;
  Timer? _retagTimer;
  int _requestGen = 0;
  bool _disposed = false;
  Set<String> _seenFolders = <String>{};
  Set<String> _seenFiles = <String>{};

  @override
  FolderBrowseState build() {
    _disposed = false;
    _seenFolders = <String>{};
    _seenFiles = <String>{};
    final uid = ref.watch(viewedCloudAccountUidProvider(kind));
    final service = ref.watch(folderBrowseServiceProvider(kind));
    final interval = ref.watch(browseRefreshIntervalProvider);
    ref.onDispose(() {
      _disposed = true;
      _retagTimer?.cancel();
      _retagTimer = null;
      _cancelInFlight();
      _seenFolders.clear();
      _seenFiles.clear();
    });
    if (uid == null) {
      return const FolderBrowseState();
    }
    retryAfterUnlock(
      ref,
      kind,
      failed: () => state.error != null,
      retry: () => unawaited(state.loadMoreFailed ? loadMore() : refresh()),
    );
    // Tags are read a few songs a second: one re-read for all the writes of
    // [interval], and no timer while nothing writes.
    final writes = service.trackWrites.listen((_) {
      _retagTimer ??= Timer(interval, () => unawaited(_retag(service, uid)));
    });
    ref.onDispose(() => unawaited(writes.cancel()));
    unawaited(
      _loadLevel(uid: uid, trail: const [], refresh: false, initial: true),
    );
    return FolderBrowseState(accountUid: uid, loading: true);
  }

  /// Puts what `tracks` now says on the rows shown, and changes nothing else.
  Future<void> _retag(FolderBrowseService service, String uid) async {
    _retagTimer = null;
    try {
      final changed = await service.changedRows(uid, state.files);
      if (_disposed || state.accountUid != uid || changed.isEmpty) return;
      state = FolderBrowseState(
        accountUid: uid,
        trail: state.trail,
        folders: state.folders,
        files: [
          for (final file in state.files) changed[file.item.locator] ?? file,
        ],
        nextPageToken: state.nextPageToken,
        loading: state.loading,
        loadingMore: state.loadingMore,
        offline: state.offline,
        error: state.error,
        loadMoreFailed: state.loadMoreFailed,
        stalled: state.stalled,
      );
    } catch (error) {
      _log.warning('folder rows not read again: ${error.runtimeType}');
    }
  }

  /// Opens a child [folder], appending its id and name to the trail.
  Future<void> open(CloudFolder folder) {
    if (_disposed) return Future.value();
    final uid = state.accountUid;
    if (uid == null) return Future.value();
    final nextTrail = [
      ...state.trail,
      FolderTrailEntry(id: folder.id, name: folder.name),
    ];
    return _loadLevel(uid: uid, trail: nextTrail, refresh: false);
  }

  /// Opens a [folder] chosen from search results using its recorded walked
  /// trail when known, falling back to a single-step trail from account root.
  Future<void> openFromSearch(CloudFolder folder) {
    if (_disposed) return Future.value();
    final uid = state.accountUid;
    if (uid == null) return Future.value();
    final nextTrail =
        ref.read(folderSessionEntriesProvider).trailFor(uid, folder.id) ??
        [FolderTrailEntry(id: folder.id, name: folder.name)];
    return _loadLevel(uid: uid, trail: nextTrail, refresh: false);
  }

  /// Returns the walked trail leading to [folderId] (inclusive) when known in
  /// this session for the viewed account, or null when not discovered by
  /// walking or after pruning.
  List<FolderTrailEntry>? trailFor(String folderId) {
    final uid = state.accountUid;
    if (uid == null) return null;
    return ref.read(folderSessionEntriesProvider).trailFor(uid, folderId);
  }

  /// Steps back one level in the trail. Returns false when already at root.
  Future<bool> back() async {
    if (_disposed) return false;
    final uid = state.accountUid;
    if (uid == null || state.trail.isEmpty) return false;
    final leftId = state.trail.last.id;
    final nextTrail = state.trail.sublist(0, state.trail.length - 1);
    await _loadLevel(
      uid: uid,
      trail: nextTrail,
      refresh: false,
      targetFolderId: leftId,
    );
    return true;
  }

  /// Jumps to a trail prefix of length [depth] (`0` = account root).
  Future<void> jumpTo(int depth) {
    if (_disposed) return Future.value();
    final uid = state.accountUid;
    if (uid == null) return Future.value();
    final clamped = depth.clamp(0, state.trail.length);
    if (clamped == state.trail.length) return Future.value();
    final leftId = state.trail[clamped].id;
    final nextTrail = state.trail.sublist(0, clamped);
    return _loadLevel(
      uid: uid,
      trail: nextTrail,
      refresh: false,
      targetFolderId: leftId,
    );
  }

  /// Whether the open folder is listed from the Library.
  bool get listsFromLibrary {
    final uid = state.accountUid;
    final folderId = state.currentFolderId;
    return uid != null &&
        folderId != null &&
        ref
            .read(folderBrowseServiceProvider(kind))
            .listsFromLibrary(uid, folderId);
  }

  /// Pull-to-refresh or retry for the current level, bypassing the session
  /// cache for its first page and discarding cached continuation pages.
  Future<void> refresh() async {
    if (_disposed) return;
    final uid = state.accountUid;
    if (uid == null) return;
    final folderId = state.currentFolderId;
    // The Library only learns of new songs from a scan.
    if (listsFromLibrary) {
      final sync = ref.read(cloudSyncProvider);
      final tagging = Completer<void>();
      final status = sync.watch(uid).listen((s) {
        if (s.phase == SyncPhase.enriching && !tagging.isCompleted) {
          tagging.complete();
        }
      });
      try {
        // The tags of what was listed may take an hour to read: the list does
        // not wait for them.
        await Future.any([
          sync.trigger(uid, keys: {folderId!}),
          tagging.future,
        ]);
      } catch (error) {
        // The status of the account says what failed; the rows stay.
        _log.warning('folder scan failed: ${error.runtimeType}');
      } finally {
        unawaited(status.cancel());
      }
      if (_disposed ||
          state.accountUid != uid ||
          state.currentFolderId != folderId) {
        return;
      }
    }
    return _loadLevel(uid: uid, trail: state.trail, refresh: true);
  }

  /// Reads the current level again, from the session cache while that is valid.
  Future<void> reload() {
    if (_disposed) return Future.value();
    final uid = state.accountUid;
    if (uid == null) return Future.value();
    return _loadLevel(uid: uid, trail: state.trail, refresh: false);
  }

  /// Loads the next page of the current level and appends folders and files.
  Future<void> loadMore() async {
    if (_disposed) return;
    final current = state;
    final uid = current.accountUid;
    final nextToken = current.nextPageToken;
    if (uid == null ||
        nextToken == null ||
        current.loading ||
        current.loadingMore) {
      return;
    }

    final service = ref.read(folderBrowseServiceProvider(kind));
    final gen = ++_requestGen;
    final token = _startToken();
    final nextSeenFolders = Set<String>.of(_seenFolders);
    final nextSeenFiles = Set<String>.of(_seenFiles);
    state = FolderBrowseState(
      accountUid: uid,
      trail: current.trail,
      folders: current.folders,
      files: current.files,
      nextPageToken: nextToken,
      loadingMore: true,
    );

    try {
      final (:result, :asked, :looped, :capped) = await readPastEmptyPages(
        from: nextToken,
        read: (pageToken) => service.level(
          uid,
          folderId: current.currentFolderId,
          trailIds: current.trailIds,
          pageToken: pageToken,
          cancel: token,
        ),
        // Nothing this list does not show already.
        isEmpty: (level) =>
            level.folders.every((e) => nextSeenFolders.contains(e.folder.id)) &&
            level.files.every((e) => nextSeenFiles.contains(e.item.locator)),
        next: (level) => level.nextPageToken,
        failed: (e) => browseOperationError(e, 'folder next page'),
      );
      if (_disposed || gen != _requestGen) return;

      switch (result) {
        case BrowseItems(:final value):
          final following = looped ? null : value.nextPageToken;
          final addedFolders = <BrowsedFolder>[
            for (final entry in value.folders)
              if (nextSeenFolders.add(entry.folder.id)) entry,
          ];
          final addedFiles = <BrowsedFile>[
            for (final entry in value.files)
              if (nextSeenFiles.add(entry.item.locator)) entry,
          ];
          _seenFolders = nextSeenFolders;
          _seenFiles = nextSeenFiles;
          final allFolders = [...current.folders, ...addedFolders];
          final allFiles = [...state.files, ...addedFiles];
          final session = ref.read(folderSessionEntriesProvider);
          if (following == null) {
            session.replaceLevel(
              uid,
              current.currentFolderId,
              FolderBrowseLevel(folders: allFolders, files: allFiles),
            );
          } else {
            session.appendPage(
              uid,
              current.currentFolderId,
              FolderBrowseLevel(
                folders: addedFolders,
                files: addedFiles,
                nextPageToken: following,
              ),
            );
          }
          state = FolderBrowseState(
            accountUid: uid,
            trail: current.trail,
            folders: allFolders,
            files: allFiles,
            nextPageToken: following,
            stalled: capped,
          );
        case BrowseOffline():
          state = FolderBrowseState(
            accountUid: uid,
            trail: current.trail,
            folders: current.folders,
            files: state.files,
            nextPageToken: asked,
            offline: true,
          );
        case BrowseFailure(:final error):
          state = FolderBrowseState(
            accountUid: uid,
            trail: current.trail,
            folders: current.folders,
            files: state.files,
            nextPageToken: asked,
            error: error,
            loadMoreFailed: true,
          );
      }
    } catch (error) {
      if (_disposed || gen != _requestGen) return;
      state = FolderBrowseState(
        accountUid: uid,
        trail: current.trail,
        folders: current.folders,
        files: state.files,
        nextPageToken: nextToken,
        error: _safeError(error),
        loadMoreFailed: true,
      );
    } finally {
      _clearToken(token);
    }
  }

  Future<void> _loadLevel({
    required String uid,
    required List<FolderTrailEntry> trail,
    required bool refresh,
    bool initial = false,
    String? targetFolderId,
  }) async {
    final service = ref.read(folderBrowseServiceProvider(kind));
    final gen = ++_requestGen;
    final token = _startToken();
    final folderId = trail.isEmpty ? null : trail.last.id;
    final trailIds = [for (final entry in trail) entry.id];
    final nextSeenFolders = <String>{};
    final nextSeenFiles = <String>{};
    final immutableTrail = List<FolderTrailEntry>.unmodifiable(trail);
    final sameLevelRefresh =
        !initial &&
        state.accountUid == uid &&
        listEquals(state.trail, immutableTrail);
    final prevFolders = sameLevelRefresh
        ? state.folders
        : const <BrowsedFolder>[];
    final prevFiles = sameLevelRefresh ? state.files : const <BrowsedFile>[];
    final prevNextToken = sameLevelRefresh ? state.nextPageToken : null;

    if (!initial) {
      state = FolderBrowseState(
        accountUid: uid,
        trail: immutableTrail,
        folders: prevFolders,
        files: prevFiles,
        nextPageToken: prevNextToken,
        loading: true,
      );
    }

    final allFolders = <BrowsedFolder>[];
    final allFiles = <BrowsedFile>[];
    String? nextToken;
    var loadedFirstPage = false;

    // A read again that stops before it has a row says nothing about the rows
    // on screen: only the end of the folder empties it.
    bool keepsShown() =>
        allFolders.isEmpty &&
        allFiles.isEmpty &&
        (prevFolders.isNotEmpty || prevFiles.isNotEmpty);
    void stopWithShown({
      bool offline = false,
      SourceError? error,
      String? token,
      bool stalled = false,
    }) => state = FolderBrowseState(
      accountUid: uid,
      trail: immutableTrail,
      folders: prevFolders,
      files: state.files,
      nextPageToken: token ?? prevNextToken,
      offline: offline,
      error: error,
      stalled: stalled,
    );

    try {
      final result = await service.level(
        uid,
        folderId: folderId,
        trailIds: trailIds,
        refresh: refresh,
        cancel: token,
      );
      if (_disposed || gen != _requestGen) return;

      switch (result) {
        case BrowseItems(:final value):
          loadedFirstPage = true;
          for (final entry in value.folders) {
            if (nextSeenFolders.add(entry.folder.id)) allFolders.add(entry);
          }
          for (final entry in value.files) {
            if (nextSeenFiles.add(entry.item.locator)) allFiles.add(entry);
          }
          nextToken = value.nextPageToken;
        case BrowseOffline():
          if (keepsShown()) return stopWithShown(offline: true);
          state = FolderBrowseState(
            accountUid: uid,
            trail: immutableTrail,
            offline: true,
          );
          return;
        case BrowseFailure(:final error):
          if (keepsShown() && keepsRowsOn(error)) {
            return stopWithShown(error: error);
          }
          state = FolderBrowseState(
            accountUid: uid,
            trail: immutableTrail,
            error: error,
          );
          return;
      }

      // Reads on until something shows, or the folder just left does.
      bool nothing() => allFolders.isEmpty && allFiles.isEmpty;
      // A list from the Library read again keeps as many rows as it showed.
      final keep = folderId != null && service.listsFromLibrary(uid, folderId)
          ? prevFiles.length
          : 0;
      bool wanted() =>
          nothing() ||
          allFiles.length < keep ||
          (targetFolderId != null && !nextSeenFolders.contains(targetFolderId));
      var stalled = false;
      if (wanted() && nextToken != null) {
        final seenTokens = <String>{};
        var emptyRun = nothing() ? 1 : 0;
        while (nextToken != null && wanted()) {
          if (!seenTokens.add(nextToken)) {
            // A token that comes back with nothing leads nowhere.
            if (nothing()) nextToken = null;
            break;
          }
          if (emptyRun >= maxEmptyPages) {
            stalled = true;
            break;
          }
          final shown = allFolders.length + allFiles.length;
          final pageResult = await service.level(
            uid,
            folderId: folderId,
            trailIds: trailIds,
            pageToken: nextToken,
            cancel: token,
          );
          if (_disposed || gen != _requestGen) return;
          switch (pageResult) {
            case BrowseItems(:final value):
              for (final entry in value.folders) {
                if (nextSeenFolders.add(entry.folder.id)) {
                  allFolders.add(entry);
                }
              }
              for (final entry in value.files) {
                if (nextSeenFiles.add(entry.item.locator)) {
                  allFiles.add(entry);
                }
              }
              nextToken = value.nextPageToken;
              emptyRun = allFolders.length + allFiles.length == shown
                  ? emptyRun + 1
                  : 0;
            case BrowseOffline():
              if (keepsShown()) return stopWithShown(offline: true);
              _seenFolders = nextSeenFolders;
              _seenFiles = nextSeenFiles;
              ref
                  .read(folderSessionEntriesProvider)
                  .appendPage(
                    uid,
                    folderId,
                    FolderBrowseLevel(
                      folders: allFolders,
                      files: allFiles,
                      nextPageToken: nextToken,
                    ),
                  );
              state = FolderBrowseState(
                accountUid: uid,
                trail: immutableTrail,
                folders: allFolders,
                files: allFiles,
                nextPageToken: nextToken,
                offline: true,
              );
              return;
            case BrowseFailure(:final error):
              if (keepsShown()) return stopWithShown(error: error);
              _seenFolders = nextSeenFolders;
              _seenFiles = nextSeenFiles;
              ref
                  .read(folderSessionEntriesProvider)
                  .appendPage(
                    uid,
                    folderId,
                    FolderBrowseLevel(
                      folders: allFolders,
                      files: allFiles,
                      nextPageToken: nextToken,
                    ),
                  );
              state = FolderBrowseState(
                accountUid: uid,
                trail: immutableTrail,
                folders: allFolders,
                files: allFiles,
                nextPageToken: nextToken,
                error: error,
                loadMoreFailed: true,
              );
              return;
          }
        }
      }

      // Read on goes from where this read got to.
      if (stalled && keepsShown()) {
        return stopWithShown(token: nextToken, stalled: true);
      }
      _seenFolders = nextSeenFolders;
      _seenFiles = nextSeenFiles;
      final level = FolderBrowseLevel(
        folders: allFolders,
        files: allFiles,
        nextPageToken: nextToken,
      );
      final session = ref.read(folderSessionEntriesProvider);
      if (nextToken == null) {
        session.replaceLevel(uid, folderId, level);
      } else {
        session.appendPage(uid, folderId, level);
      }
      state = FolderBrowseState(
        accountUid: uid,
        trail: immutableTrail,
        folders: allFolders,
        files: allFiles,
        nextPageToken: nextToken,
        stalled: stalled,
      );
    } catch (error) {
      if (_disposed || gen != _requestGen) return;
      final err = _safeError(error);
      if (loadedFirstPage) {
        if (keepsShown()) return stopWithShown(error: err);
        _seenFolders = nextSeenFolders;
        _seenFiles = nextSeenFiles;
        state = FolderBrowseState(
          accountUid: uid,
          trail: immutableTrail,
          folders: allFolders,
          files: allFiles,
          nextPageToken: nextToken,
          error: err,
          loadMoreFailed: true,
        );
      } else {
        if (keepsShown() && keepsRowsOn(err)) return stopWithShown(error: err);
        state = FolderBrowseState(
          accountUid: uid,
          trail: immutableTrail,
          error: err,
        );
      }
    } finally {
      _clearToken(token);
    }
  }

  CancelToken _startToken() {
    _activeCancel?.cancel();
    final token = CancelToken();
    _activeCancel = token;
    return token;
  }

  void _clearToken(CancelToken token) {
    if (identical(_activeCancel, token)) {
      _activeCancel = null;
    }
  }

  void _cancelInFlight() {
    _requestGen++;
    _activeCancel?.cancel();
    _activeCancel = null;
  }
}

final folderBrowseControllerProvider = NotifierProvider.autoDispose
    .family<FolderBrowseController, FolderBrowseState, String>(
      FolderBrowseController.new,
    );

/// For a source that has put root folders of account [uid] back: the cached
/// root is dropped, and a browser showing that root reads it again. Not to be
/// called while a provider builds.
void refreshCloudRoot(Ref ref, String kind, String uid) {
  ref
      .read(browseSessionCacheProvider)
      .invalidateWhere(
        FolderBrowseService.cacheKind,
        uid,
        FolderBrowseService.isRootPage,
      );
  final browser = folderBrowseControllerProvider(kind);
  // Reading it would create it, and ask the server with nobody looking.
  if (!ref.read(browser.exists)) return;
  final state = ref.read(browser);
  if (state.accountUid != uid || state.trail.isNotEmpty) return;
  unawaited(ref.read(browser.notifier).refresh());
}

/// For a source that now shows fewer folders of account [uid]: forgets all that
/// was listed of it, and a browser or folder search showing it starts over at
/// the root. The Library keeps its songs. Not to be called while a provider
/// builds.
void forgetCloudListings(Ref ref, String kind, String uid) {
  ref
      .read(browseSessionCacheProvider)
      .invalidateWhere(FolderBrowseService.cacheKind, uid, (_) => true);
  ref.read(folderSessionEntriesProvider).clearAccount(uid);
  ref.read(folderListedProvider).removeWhere((folder) => folder.$1 == uid);
  // Rebuilds the searches of this account, dropping what they kept.
  ref.invalidate(cloudAccountRunnerProvider(uid));
  if (ref.read(viewedCloudAccountUidProvider(kind)) != uid) return;
  // Cancels what it reads, and reads the root.
  ref.invalidate(folderBrowseControllerProvider(kind));
  final search = cloudFolderSearchProvider(kind);
  if (ref.read(search.exists)) {
    ref.read(search.notifier).searchWholeAccount();
  }
}

SourceError _safeError(Object error) =>
    error is SourceError ? error : const SourceError(SourceErrorKind.protocol);
