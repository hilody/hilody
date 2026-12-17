import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../foundation/async/cancel_token.dart';
import '../../../../storage/domain/cloud/cloud_folder.dart';
import '../../../../storage/domain/cloud/source_error.dart';
import '../../../domain/cloud/browse/browse_result.dart';
import 'cloud_browse_lookup.dart';
import 'folder_session_entries.dart';

/// One folder step in the user's navigation trail.
final class FolderTrailEntry {
  const FolderTrailEntry({required this.id, required this.name});

  final String id;
  final String name;

  @override
  bool operator ==(Object other) =>
      other is FolderTrailEntry && other.id == id && other.name == name;

  @override
  int get hashCode => Object.hash(id, name);
}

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
  int _requestGen = 0;
  bool _disposed = false;
  Set<String> _seenFolders = <String>{};
  Set<String> _seenFiles = <String>{};
  Map<String, List<FolderTrailEntry>> _knownTrails =
      <String, List<FolderTrailEntry>>{};

  @override
  FolderBrowseState build() {
    _disposed = false;
    _seenFolders = <String>{};
    _seenFiles = <String>{};
    _knownTrails = <String, List<FolderTrailEntry>>{};
    final uid = ref.watch(viewedCloudAccountUidProvider(kind));
    ref.watch(folderBrowseServiceProvider(kind));
    ref.onDispose(() {
      _disposed = true;
      _cancelInFlight();
      _seenFolders.clear();
      _seenFiles.clear();
      _knownTrails.clear();
    });
    if (uid == null) {
      return const FolderBrowseState();
    }
    unawaited(
      _loadLevel(uid: uid, trail: const [], refresh: false, initial: true),
    );
    return FolderBrowseState(accountUid: uid, loading: true);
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
        _knownTrails[folder.id] ??
        [FolderTrailEntry(id: folder.id, name: folder.name)];
    return _loadLevel(uid: uid, trail: nextTrail, refresh: false);
  }

  /// Returns the walked trail leading to [folderId] (inclusive) when known in
  /// this session, or null when the folder was not discovered by walking.
  List<FolderTrailEntry>? trailFor(String folderId) => _knownTrails[folderId];

  /// Steps back one level in the trail. Returns false when already at root.
  Future<bool> back() async {
    if (_disposed) return false;
    final uid = state.accountUid;
    if (uid == null || state.trail.isEmpty) return false;
    final nextTrail = state.trail.sublist(0, state.trail.length - 1);
    await _loadLevel(uid: uid, trail: nextTrail, refresh: false);
    return true;
  }

  /// Jumps to a trail prefix of length [depth] (`0` = account root).
  Future<void> jumpTo(int depth) {
    if (_disposed) return Future.value();
    final uid = state.accountUid;
    if (uid == null) return Future.value();
    final clamped = depth.clamp(0, state.trail.length);
    if (clamped == state.trail.length) return Future.value();
    final nextTrail = state.trail.sublist(0, clamped);
    return _loadLevel(uid: uid, trail: nextTrail, refresh: false);
  }

  /// Pull-to-refresh or retry for the current level, bypassing the session
  /// cache for its first page and discarding cached continuation pages.
  Future<void> refresh() {
    if (_disposed) return Future.value();
    final uid = state.accountUid;
    if (uid == null) return Future.value();
    return _loadLevel(uid: uid, trail: state.trail, refresh: true);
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
      final result = await service.level(
        uid,
        folderId: current.currentFolderId,
        trailIds: current.trailIds,
        pageToken: nextToken,
        cancel: token,
      );
      if (_disposed || gen != _requestGen) return;

      switch (result) {
        case BrowseItems(:final value):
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
          _recordTrails(current.trail, addedFolders);
          final allFolders = [...current.folders, ...addedFolders];
          final allFiles = [...current.files, ...addedFiles];
          final session = ref.read(folderSessionEntriesProvider);
          if (value.nextPageToken == null) {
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
                nextPageToken: value.nextPageToken,
              ),
            );
          }
          state = FolderBrowseState(
            accountUid: uid,
            trail: current.trail,
            folders: allFolders,
            files: allFiles,
            nextPageToken: value.nextPageToken,
          );
        case BrowseOffline():
          state = FolderBrowseState(
            accountUid: uid,
            trail: current.trail,
            folders: current.folders,
            files: current.files,
            nextPageToken: nextToken,
            offline: true,
          );
        case BrowseFailure(:final error):
          state = FolderBrowseState(
            accountUid: uid,
            trail: current.trail,
            folders: current.folders,
            files: current.files,
            nextPageToken: nextToken,
            error: error,
          );
      }
    } catch (error) {
      if (_disposed || gen != _requestGen) return;
      state = FolderBrowseState(
        accountUid: uid,
        trail: current.trail,
        folders: current.folders,
        files: current.files,
        nextPageToken: nextToken,
        error: _safeError(error),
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
  }) async {
    final service = ref.read(folderBrowseServiceProvider(kind));
    final gen = ++_requestGen;
    final token = _startToken();
    final folderId = trail.isEmpty ? null : trail.last.id;
    final trailIds = [for (final entry in trail) entry.id];
    final nextSeenFolders = <String>{};
    final nextSeenFiles = <String>{};

    if (!initial && (refresh || state.trail != trail)) {
      state = FolderBrowseState(
        accountUid: uid,
        trail: List<FolderTrailEntry>.unmodifiable(trail),
        folders: refresh ? state.folders : const [],
        files: refresh ? state.files : const [],
        nextPageToken: refresh ? state.nextPageToken : null,
        loading: true,
      );
    }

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
          final dedupedFolders = <BrowsedFolder>[
            for (final entry in value.folders)
              if (nextSeenFolders.add(entry.folder.id)) entry,
          ];
          final dedupedFiles = <BrowsedFile>[
            for (final entry in value.files)
              if (nextSeenFiles.add(entry.item.locator)) entry,
          ];
          _seenFolders = nextSeenFolders;
          _seenFiles = nextSeenFiles;
          _recordTrails(trail, dedupedFolders);
          final level = FolderBrowseLevel(
            folders: dedupedFolders,
            files: dedupedFiles,
            nextPageToken: value.nextPageToken,
          );
          final session = ref.read(folderSessionEntriesProvider);
          if (value.nextPageToken == null) {
            session.replaceLevel(uid, folderId, level);
          } else {
            session.appendPage(uid, folderId, level);
          }
          state = FolderBrowseState(
            accountUid: uid,
            trail: List<FolderTrailEntry>.unmodifiable(trail),
            folders: dedupedFolders,
            files: dedupedFiles,
            nextPageToken: value.nextPageToken,
          );
        case BrowseOffline():
          state = FolderBrowseState(
            accountUid: uid,
            trail: List<FolderTrailEntry>.unmodifiable(trail),
            offline: true,
          );
        case BrowseFailure(:final error):
          state = FolderBrowseState(
            accountUid: uid,
            trail: List<FolderTrailEntry>.unmodifiable(trail),
            error: error,
          );
      }
    } catch (error) {
      if (_disposed || gen != _requestGen) return;
      state = FolderBrowseState(
        accountUid: uid,
        trail: List<FolderTrailEntry>.unmodifiable(trail),
        error: _safeError(error),
      );
    } finally {
      _clearToken(token);
    }
  }

  void _recordTrails(
    List<FolderTrailEntry> parentTrail,
    List<BrowsedFolder> folders,
  ) {
    for (final entry in folders) {
      _knownTrails[entry.folder.id] = List<FolderTrailEntry>.unmodifiable([
        ...parentTrail,
        FolderTrailEntry(id: entry.folder.id, name: entry.folder.name),
      ]);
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

SourceError _safeError(Object error) =>
    error is SourceError ? error : const SourceError(SourceErrorKind.protocol);
