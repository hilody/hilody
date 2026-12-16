import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../foundation/async/cancel_token.dart';
import '../../../../storage/domain/cloud/cloud_folder.dart';
import '../../../../storage/domain/cloud/source_error.dart';
import '../../../domain/cloud/browse/browse_result.dart';
import 'cloud_browse_providers.dart';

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
/// listed entries for local session search, and cancels in-flight requests on
/// navigation, account switch, or dispose.
final class FolderBrowseController extends Notifier<FolderBrowseState> {
  FolderBrowseController(this.kind);

  final String kind;

  CancelToken? _activeCancel;
  int _requestGen = 0;
  bool _disposed = false;

  @override
  FolderBrowseState build() {
    _disposed = false;
    final uid = ref.watch(viewedCloudAccountUidProvider(kind));
    ref.watch(folderBrowseServiceProvider(kind));
    ref.onDispose(() {
      _disposed = true;
      _cancelInFlight();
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
    final uid = state.accountUid;
    if (_disposed || uid == null) return Future.value();
    final nextTrail = [
      ...state.trail,
      FolderTrailEntry(id: folder.id, name: folder.name),
    ];
    return _loadLevel(uid: uid, trail: nextTrail, refresh: false);
  }

  /// Steps back one level in the trail. Returns false when already at root.
  Future<bool> back() async {
    final uid = state.accountUid;
    if (_disposed || uid == null || state.trail.isEmpty) return false;
    final nextTrail = state.trail.sublist(0, state.trail.length - 1);
    await _loadLevel(uid: uid, trail: nextTrail, refresh: false);
    return true;
  }

  /// Jumps to a trail prefix of length [depth] (`0` = account root).
  Future<void> jumpTo(int depth) {
    final uid = state.accountUid;
    if (_disposed || uid == null) return Future.value();
    final clamped = depth.clamp(0, state.trail.length);
    if (clamped == state.trail.length) return Future.value();
    final nextTrail = state.trail.sublist(0, clamped);
    return _loadLevel(uid: uid, trail: nextTrail, refresh: false);
  }

  /// Pull-to-refresh or retry for the current level, bypassing the session
  /// cache for its first page.
  Future<void> refresh() {
    final uid = state.accountUid;
    if (_disposed || uid == null) return Future.value();
    return _loadLevel(uid: uid, trail: state.trail, refresh: true);
  }

  /// Loads the next page of the current level and appends folders and files.
  Future<void> loadMore() async {
    final current = state;
    final uid = current.accountUid;
    final nextToken = current.nextPageToken;
    if (_disposed ||
        uid == null ||
        nextToken == null ||
        current.loading ||
        current.loadingMore) {
      return;
    }

    final service = ref.read(folderBrowseServiceProvider(kind));
    final gen = ++_requestGen;
    final token = _startToken();
    state = FolderBrowseState(
      accountUid: uid,
      trail: current.trail,
      folders: current.folders,
      files: current.files,
      nextPageToken: nextToken,
      loadingMore: true,
    );

    final result = await service.level(
      uid,
      folderId: current.currentFolderId,
      trailIds: current.trailIds,
      pageToken: nextToken,
      cancel: token,
    );
    if (_disposed || gen != _requestGen) return;
    _clearToken(token);

    switch (result) {
      case BrowseItems(:final value):
        ref.read(folderSessionEntriesProvider).record(uid, value);
        state = FolderBrowseState(
          accountUid: uid,
          trail: current.trail,
          folders: [...current.folders, ...value.folders],
          files: [...current.files, ...value.files],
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

    final result = await service.level(
      uid,
      folderId: folderId,
      trailIds: trailIds,
      refresh: refresh,
      cancel: token,
    );
    if (_disposed || gen != _requestGen) return;
    _clearToken(token);

    switch (result) {
      case BrowseItems(:final value):
        ref.read(folderSessionEntriesProvider).record(uid, value);
        state = FolderBrowseState(
          accountUid: uid,
          trail: List<FolderTrailEntry>.unmodifiable(trail),
          folders: value.folders,
          files: value.files,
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
