import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../database/remote_library_folders.dart';
import '../../../../database/state/database_providers.dart';
import '../../../../platform/state/network_cost_provider.dart';
import '../../../../platform/state/platform_providers.dart';
import '../../../../storage/data/subsonic/subsonic_provider.dart';
import '../../../../storage/domain/cloud/browse/browse_page.dart';
import '../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../../storage/domain/cloud/browse/folder_cloud_browse.dart';
import '../../../../storage/domain/cloud/browse/library_cloud_browse.dart';
import '../../../data/cloud/browse/account_browse_runner.dart';
import '../../../data/cloud/browse/browse_cover_cache.dart';
import '../../../data/cloud/browse/browse_for.dart';
import '../../../data/cloud/browse/browse_session_cache.dart';
import '../../../data/cloud/browse/browse_track_writer.dart';
import '../../../data/cloud/browse/folder_browse_service.dart';
import '../../../data/cloud/browse/library_browse_service.dart';
import '../../../data/cloud/cloud_accounts_query.dart';
import '../../../data/cloud/subsonic/subsonic_cover_import.dart';
import '../../../domain/cloud/browse/browse_result.dart';
import '../../scan/read_rules_settings.dart';
import '../cloud_account_prefs_provider.dart';
import '../cloud_account_states_impl.dart';

/// Resolves the browse capability object (`LibraryCloudBrowse` and/or
/// `FolderCloudBrowse`) for [uid], or null if the account does not support
/// cloud browsing.
typedef CloudBrowseLookup = Future<Object?> Function(String uid);

/// Auth hooks used by [AccountBrowseRunner] to check login state and report
/// 401 failures back to the sync controller.
typedef CloudBrowseAuth = ({
  bool Function(String uid) isNeedsLogin,
  void Function(String uid) reportAuthFailed,
});

/// Callback invoked when the user opens browse content on [uid].
typedef CloudBrowseTouch = Future<void> Function(String uid);

/// Returns live library folder keys for a folder-capable cloud account.
typedef LiveLibraryFolderKeysLookup = Future<Set<String>> Function(String uid);

/// Session-scoped store of folder entries already listed per account, used for
/// local folder search when the server does not support server-side search.
final class FolderSessionEntries {
  final _foldersByAccount = <String, Map<String, BrowsedFolder>>{};
  final _filesByAccount = <String, Map<String, BrowsedFile>>{};

  void record(String uid, FolderBrowseLevel level) {
    final folders = _foldersByAccount.putIfAbsent(
      uid,
      () => <String, BrowsedFolder>{},
    );
    for (final entry in level.folders) {
      folders[entry.folder.id] = entry;
    }
    final files = _filesByAccount.putIfAbsent(
      uid,
      () => <String, BrowsedFile>{},
    );
    for (final entry in level.files) {
      files[entry.item.locator] = entry;
    }
  }

  Iterable<BrowsedFolder> foldersOf(String uid) =>
      _foldersByAccount[uid]?.values ?? const Iterable.empty();

  Iterable<BrowsedFile> filesOf(String uid) =>
      _filesByAccount[uid]?.values ?? const Iterable.empty();

  void clearAccount(String uid) {
    _foldersByAccount.remove(uid);
    _filesByAccount.remove(uid);
  }

  void clear() {
    _foldersByAccount.clear();
    _filesByAccount.clear();
  }
}

/// Currently viewed cloud account uid for [kind], resolved from
/// [cloudAccountPrefsProvider] and the live accounts in [cloudAccountsProvider].
final viewedCloudAccountUidProvider = Provider.family<String?, String>((
  ref,
  kind,
) {
  final accounts = ref.watch(cloudAccountsProvider).value;
  if (accounts == null) return null;
  final kindUids = [
    for (final account in accounts)
      if (account.kind == kind) account.uid,
  ];
  if (kindUids.isEmpty) return null;
  return ref.watch(cloudAccountPrefsProvider).viewing(kind, kindUids);
});

/// Currently viewed [CloudAccountView] for [kind], or null when none is live.
final viewedCloudAccountProvider = Provider.family<CloudAccountView?, String>((
  ref,
  kind,
) {
  final uid = ref.watch(viewedCloudAccountUidProvider(kind));
  if (uid == null) return null;
  final accounts = ref.watch(cloudAccountsProvider).value;
  if (accounts == null) return null;
  for (final account in accounts) {
    if (account.uid == uid) return account;
  }
  return null;
});

/// Resolves the browse capability adapter for an account via
/// `cloudStorageProvider(uid)` and [browseFor].
final cloudBrowseLookupProvider = Provider<CloudBrowseLookup>((ref) {
  return (uid) async {
    final storage = await ref.read(cloudStorageProvider(uid).future);
    return browseFor(storage, uid);
  };
});

/// Auth state and 401 reporting hooks wired to [cloudSyncProvider].
final cloudBrowseAuthProvider = Provider<CloudBrowseAuth>((ref) {
  return (
    isNeedsLogin: (uid) =>
        ref.read(cloudSyncProvider).status(uid).phase == SyncPhase.needsLogin,
    reportAuthFailed: (uid) =>
        ref.read(cloudSyncProvider).reportAuthFailed(uid),
  );
});

/// Touch hook wired to [cloudAccountRepositoryProvider] for recording account
/// activity when browse content is opened.
final cloudBrowseTouchProvider = Provider<CloudBrowseTouch>(
  (ref) =>
      (uid) => ref.read(cloudAccountRepositoryProvider).events.touch(uid),
);

/// Reads live library folder keys for [uid] from [appDatabaseProvider].
final liveLibraryFolderKeysProvider = Provider<LiveLibraryFolderKeysLookup>((
  ref,
) {
  return (uid) async {
    final db = ref.read(appDatabaseProvider);
    final account = await CloudAccountsQuery(db).find(uid);
    if (account == null || account.source.deletedAt != null) {
      return const <String>{};
    }
    final folders = await liveRemoteLibraryFolders(db, account.source.id);
    return {for (final folder in folders) folder.folderKey};
  };
});

/// Session-scoped LRU cache shared across cloud browse services.
final browseSessionCacheProvider = Provider<BrowseSessionCache>((ref) {
  final cache = BrowseSessionCache();
  ref.onDispose(cache.clear);
  return cache;
});

/// Session-scoped LRU cache for interactive browse cover thumbnails.
final browseCoverCacheProvider = Provider<BrowseCoverCache>((ref) {
  final cost = ref.watch(networkCostProvider);
  final cache = BrowseCoverCache(networkCost: () => cost.current);
  ref.onDispose(cache.clear);
  return cache;
});

/// Session-scoped registry of listed folder entries per account for local search.
final folderSessionEntriesProvider = Provider<FolderSessionEntries>((ref) {
  final entries = FolderSessionEntries();
  ref.onDispose(entries.clear);
  return entries;
});

/// One [AccountBrowseRunner] per cloud kind. Switching the viewed account
/// cancels in-flight calls for the previous account immediately.
final accountBrowseRunnerProvider =
    Provider.family<AccountBrowseRunner, String>((ref, kind) {
      final auth = ref.watch(cloudBrowseAuthProvider);
      final runner = AccountBrowseRunner(
        networkCost: () => ref.read(networkCostProvider).current,
        isNeedsLogin: auth.isNeedsLogin,
        reportAuthFailed: auth.reportAuthFailed,
      );
      runner.setViewedAccount(ref.read(viewedCloudAccountUidProvider(kind)));
      ref.listen<String?>(viewedCloudAccountUidProvider(kind), (_, next) {
        runner.setViewedAccount(next);
      });
      ref.onDispose(runner.dispose);
      return runner;
    });

/// Structured music-library browse service for [kind].
final libraryBrowseServiceProvider =
    Provider.family<LibraryBrowseService, String>((ref, kind) {
      final runner = ref.watch(accountBrowseRunnerProvider(kind));
      final cache = ref.watch(browseSessionCacheProvider);
      final lookup = ref.watch(cloudBrowseLookupProvider);
      final touch = ref.watch(cloudBrowseTouchProvider);
      return LibraryBrowseService(
        runner: runner,
        cache: cache,
        browseFor: (uid) async {
          final adapter = await lookup(uid);
          return adapter is LibraryCloudBrowse ? adapter : null;
        },
        touch: touch,
      );
    });

/// Hierarchical folder browse service for [kind].
final folderBrowseServiceProvider =
    Provider.family<FolderBrowseService, String>((ref, kind) {
      final runner = ref.watch(accountBrowseRunnerProvider(kind));
      final cache = ref.watch(browseSessionCacheProvider);
      final db = ref.watch(appDatabaseProvider);
      final lookup = ref.watch(cloudBrowseLookupProvider);
      final liveKeys = ref.watch(liveLibraryFolderKeysProvider);
      final touch = ref.watch(cloudBrowseTouchProvider);
      return FolderBrowseService(
        runner: runner,
        cache: cache,
        db: db,
        browseFor: (uid) async {
          final adapter = await lookup(uid);
          return adapter is FolderCloudBrowse ? adapter : null;
        },
        liveLibraryFolderKeys: liveKeys,
        touch: touch,
      );
    });

/// Single [BrowseTrackWriter] wired to the app database, read rules and
/// background Subsonic cover import.
final browseTrackWriterProvider = Provider<BrowseTrackWriter>((ref) {
  final db = ref.watch(appDatabaseProvider);
  final covers = SubsonicCoverImport(
    db,
    ref.watch(appPathsProvider).cacheDir.path,
  );
  return BrowseTrackWriter(
    db,
    covers: covers,
    clientFor: (uid) async {
      final storage = await ref.read(cloudStorageProvider(uid).future);
      return storage is SubsonicProvider ? storage.client : null;
    },
    readRules: () => ref.read(currentReadRulesProvider),
  );
});

/// State of a paginated cloud library tab (newest, albums, artists, playlists).
final class CloudPagedListState<T> {
  const CloudPagedListState({
    this.accountUid,
    this.items = const [],
    this.nextPageToken,
    this.loading = false,
    this.loadingMore = false,
    this.offline = false,
    this.error,
  });

  final String? accountUid;
  final List<T> items;
  final String? nextPageToken;
  final bool loading;
  final bool loadingMore;
  final bool offline;
  final SourceError? error;

  bool get hasMore => nextPageToken != null;
}

typedef _LibraryPageLoader<T> = Future<BrowseResult<BrowsePage<T>>> Function(
  LibraryBrowseService service,
  String uid, {
  String? pageToken,
  bool refresh,
  required CancelToken cancel,
});

/// Auto-disposed controller for one paginated cloud library list.
///
/// Cancels its active [CancelToken] on dispose and whenever the viewed account
/// switches, reloading from page 1 for the new account.
final class CloudPagedListController<T>
    extends Notifier<CloudPagedListState<T>> {
  CloudPagedListController(this.kind, this._load);

  final String kind;
  final _LibraryPageLoader<T> _load;

  CancelToken? _activeCancel;
  int _requestGen = 0;
  bool _disposed = false;

  @override
  CloudPagedListState<T> build() {
    _disposed = false;
    final uid = ref.watch(viewedCloudAccountUidProvider(kind));
    final service = ref.watch(libraryBrowseServiceProvider(kind));
    ref.onDispose(() {
      _disposed = true;
      _cancelInFlight();
    });
    if (uid == null) {
      return const CloudPagedListState();
    }
    unawaited(_fetchFirst(service, uid, refresh: false));
    return CloudPagedListState<T>(accountUid: uid, loading: true);
  }

  Future<void> refresh() {
    final uid = state.accountUid;
    if (uid == null || _disposed) return Future.value();
    final service = ref.read(libraryBrowseServiceProvider(kind));
    return _fetchFirst(service, uid, refresh: true);
  }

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
    final service = ref.read(libraryBrowseServiceProvider(kind));
    final gen = ++_requestGen;
    final token = _startToken();
    state = CloudPagedListState<T>(
      accountUid: uid,
      items: current.items,
      nextPageToken: nextToken,
      loadingMore: true,
    );
    final result = await _load(
      service,
      uid,
      pageToken: nextToken,
      refresh: false,
      cancel: token,
    );
    if (_disposed || gen != _requestGen) return;
    _clearToken(token);
    switch (result) {
      case BrowseItems(:final value):
        state = CloudPagedListState<T>(
          accountUid: uid,
          items: [...current.items, ...value.items],
          nextPageToken: value.nextPageToken,
        );
      case BrowseOffline():
        state = CloudPagedListState<T>(
          accountUid: uid,
          items: current.items,
          nextPageToken: nextToken,
          offline: true,
        );
      case BrowseFailure(:final error):
        state = CloudPagedListState<T>(
          accountUid: uid,
          items: current.items,
          nextPageToken: nextToken,
          error: error,
        );
    }
  }

  Future<void> _fetchFirst(
    LibraryBrowseService service,
    String uid, {
    required bool refresh,
  }) async {
    final gen = ++_requestGen;
    final token = _startToken();
    if (refresh) {
      state = CloudPagedListState<T>(
        accountUid: uid,
        items: state.items,
        nextPageToken: state.nextPageToken,
        loading: true,
      );
    }
    final result = await _load(
      service,
      uid,
      pageToken: null,
      refresh: refresh,
      cancel: token,
    );
    if (_disposed || gen != _requestGen) return;
    _clearToken(token);
    switch (result) {
      case BrowseItems(:final value):
        state = CloudPagedListState<T>(
          accountUid: uid,
          items: value.items,
          nextPageToken: value.nextPageToken,
        );
      case BrowseOffline():
        state = CloudPagedListState<T>(accountUid: uid, offline: true);
      case BrowseFailure(:final error):
        state = CloudPagedListState<T>(accountUid: uid, error: error);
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

final cloudNewestAlbumsProvider = NotifierProvider.autoDispose
    .family<
      CloudPagedListController<CloudAlbumCard>,
      CloudPagedListState<CloudAlbumCard>,
      String
    >(
      (kind) => CloudPagedListController<CloudAlbumCard>(
        kind,
        (service, uid, {pageToken, refresh = false, required cancel}) =>
            service.newest(
              uid,
              pageToken: pageToken,
              refresh: refresh,
              cancel: cancel,
            ),
      ),
    );

final cloudAlbumsProvider = NotifierProvider.autoDispose
    .family<
      CloudPagedListController<CloudAlbumCard>,
      CloudPagedListState<CloudAlbumCard>,
      String
    >(
      (kind) => CloudPagedListController<CloudAlbumCard>(
        kind,
        (service, uid, {pageToken, refresh = false, required cancel}) =>
            service.albums(
              uid,
              pageToken: pageToken,
              refresh: refresh,
              cancel: cancel,
            ),
      ),
    );

final cloudArtistsProvider = NotifierProvider.autoDispose
    .family<
      CloudPagedListController<CloudArtistCard>,
      CloudPagedListState<CloudArtistCard>,
      String
    >(
      (kind) => CloudPagedListController<CloudArtistCard>(
        kind,
        (service, uid, {pageToken, refresh = false, required cancel}) =>
            service.artists(
              uid,
              pageToken: pageToken,
              refresh: refresh,
              cancel: cancel,
            ),
      ),
    );

final cloudPlaylistsProvider = NotifierProvider.autoDispose
    .family<
      CloudPagedListController<CloudPlaylistCard>,
      CloudPagedListState<CloudPlaylistCard>,
      String
    >(
      (kind) => CloudPagedListController<CloudPlaylistCard>(
        kind,
        (service, uid, {pageToken, refresh = false, required cancel}) =>
            service.playlists(
              uid,
              pageToken: pageToken,
              refresh: refresh,
              cancel: cancel,
            ),
      ),
    );

/// Auto-disposed album detail provider; cancels its [CancelToken] on dispose
/// and reloads when the viewed account changes.
final cloudAlbumDetailProvider = FutureProvider.autoDispose
    .family<BrowseResult<CloudAlbumDetail>?, ({String kind, String id})>((
      ref,
      arg,
    ) async {
      final uid = ref.watch(viewedCloudAccountUidProvider(arg.kind));
      if (uid == null) return null;
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      return ref
          .watch(libraryBrowseServiceProvider(arg.kind))
          .album(uid, arg.id, cancel: cancel);
    });

/// Auto-disposed artist detail provider; cancels its [CancelToken] on dispose
/// and reloads when the viewed account changes.
final cloudArtistDetailProvider = FutureProvider.autoDispose
    .family<BrowseResult<CloudArtistDetail>?, ({String kind, String id})>((
      ref,
      arg,
    ) async {
      final uid = ref.watch(viewedCloudAccountUidProvider(arg.kind));
      if (uid == null) return null;
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      return ref
          .watch(libraryBrowseServiceProvider(arg.kind))
          .artist(uid, arg.id, cancel: cancel);
    });

/// Auto-disposed playlist detail provider; cancels its [CancelToken] on dispose
/// and reloads when the viewed account changes.
final cloudPlaylistDetailProvider = FutureProvider.autoDispose
    .family<BrowseResult<CloudPlaylistDetail>?, ({String kind, String id})>((
      ref,
      arg,
    ) async {
      final uid = ref.watch(viewedCloudAccountUidProvider(arg.kind));
      if (uid == null) return null;
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      return ref
          .watch(libraryBrowseServiceProvider(arg.kind))
          .playlist(uid, arg.id, cancel: cancel);
    });

/// Auto-disposed cover thumbnail provider backed by [browseCoverCacheProvider].
final cloudBrowseCoverProvider = FutureProvider.autoDispose
    .family<Uint8List?, ({String uid, String? coverRef, double cardPx})>((
      ref,
      arg,
    ) async {
      if (arg.coverRef == null || arg.coverRef!.trim().isEmpty) return null;
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      final adapter = await ref.read(cloudBrowseLookupProvider)(arg.uid);
      if (adapter is! LibraryCloudBrowse || cancel.isCancelled) return null;
      return ref
          .watch(browseCoverCacheProvider)
          .fetch(
            uid: arg.uid,
            coverRef: arg.coverRef,
            cardPx: arg.cardPx,
            browse: adapter,
            cancel: cancel,
          );
    });
