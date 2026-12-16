import 'dart:async';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Variable;
import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show ProviderException;

import '../../../../database/database.dart';
import '../../../../database/remote_library_folders.dart';
import '../../../../database/state/database_providers.dart';
import '../../../../media/domain/cover_files.dart';
import '../../../../media/domain/library_keys.dart';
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
import '../../../domain/covers/cover_file_paths.dart';
import '../../scan/read_rules_settings.dart';
import '../cloud_account_prefs_provider.dart';
import '../cloud_account_states_impl.dart';

const _localCoverLocatorChunk = 500;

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

/// Looks up existing account-scoped library artwork bytes before falling back
/// to a remote cover request.
typedef LocalLibraryCoverLookup = Future<Uint8List?> Function(
  CloudBrowseCoverRequest request,
);

/// Family argument for detail providers (`album`, `artist`, `playlist`).
typedef CloudDetailArgs = ({String kind, String id});

/// Family argument for [cloudBrowseCoverProvider].
final class CloudBrowseCoverRequest {
  const CloudBrowseCoverRequest({
    required this.kind,
    required this.uid,
    required this.cardPx,
    this.coverRef,
    this.localCoverKey,
    this.albumTitle,
    this.albumArtist,
    this.trackLocators = const [],
  });

  final String kind;
  final String uid;
  final double cardPx;
  final String? coverRef;

  /// Optional already-known library `cover_key` (e.g. from `BrowsedFile.coverKey`).
  final String? localCoverKey;

  /// Optional album title / artist for account-scoped lookup of a known
  /// library track cover before calling the server.
  final String? albumTitle;
  final String? albumArtist;

  /// Optional track locators on [uid] (e.g. from an album detail) checked for
  /// a locally imported library cover before calling the server.
  final List<String> trackLocators;

  @override
  bool operator ==(Object other) =>
      other is CloudBrowseCoverRequest &&
      other.kind == kind &&
      other.uid == uid &&
      other.cardPx == cardPx &&
      other.coverRef == coverRef &&
      other.localCoverKey == localCoverKey &&
      other.albumTitle == albumTitle &&
      other.albumArtist == albumArtist &&
      listEquals(other.trackLocators, trackLocators);

  @override
  int get hashCode => Object.hash(
    kind,
    uid,
    cardPx,
    coverRef,
    localCoverKey,
    albumTitle,
    albumArtist,
    Object.hashAll(trackLocators),
  );
}

typedef _ParentListing = ({
  Map<String, BrowsedFolder> folders,
  Map<String, BrowsedFile> files,
});

/// Session-scoped store of folder entries already listed per account and
/// parent folder, used for local folder search when the server does not
/// support server-side search.
final class FolderSessionEntries {
  final _byAccount = <String, Map<String?, _ParentListing>>{};

  /// Replaces the recorded entries for `(uid, parentFolderId)` with [level],
  /// dropping entries removed on refresh (including cached child listings
  /// beneath removed subfolders).
  void replaceLevel(
    String uid,
    String? parentFolderId,
    FolderBrowseLevel level,
  ) {
    final parents = _byAccount.putIfAbsent(
      uid,
      () => <String?, _ParentListing>{},
    );
    final previous = parents[parentFolderId];
    if (previous != null) {
      final nextFolderIds = {
        for (final entry in level.folders) entry.folder.id,
      };
      final removed = <String>[
        for (final oldId in previous.folders.keys)
          if (!nextFolderIds.contains(oldId)) oldId,
      ];
      _pruneSubtrees(parents, removed);
    }
    parents[parentFolderId] = (
      folders: {for (final entry in level.folders) entry.folder.id: entry},
      files: {for (final entry in level.files) entry.item.locator: entry},
    );
  }

  /// Appends a subsequent page of `(uid, parentFolderId)` to its listing.
  void appendPage(String uid, String? parentFolderId, FolderBrowseLevel level) {
    final parents = _byAccount.putIfAbsent(
      uid,
      () => <String?, _ParentListing>{},
    );
    final listing = parents.putIfAbsent(
      parentFolderId,
      () =>
          (folders: <String, BrowsedFolder>{}, files: <String, BrowsedFile>{}),
    );
    for (final entry in level.folders) {
      listing.folders[entry.folder.id] = entry;
    }
    for (final entry in level.files) {
      listing.files[entry.item.locator] = entry;
    }
  }

  void _pruneSubtrees(
    Map<String?, _ParentListing> parents,
    List<String> roots,
  ) {
    final queue = List<String>.of(roots);
    final visited = <String>{};
    while (queue.isNotEmpty) {
      final id = queue.removeLast();
      if (!visited.add(id)) continue;
      final removed = parents.remove(id);
      if (removed != null) {
        queue.addAll(removed.folders.keys);
      }
    }
  }

  Iterable<BrowsedFolder> foldersOf(String uid) sync* {
    final parents = _byAccount[uid];
    if (parents == null) return;
    for (final listing in parents.values) {
      yield* listing.folders.values;
    }
  }

  Iterable<BrowsedFile> filesOf(String uid) sync* {
    final parents = _byAccount[uid];
    if (parents == null) return;
    for (final listing in parents.values) {
      yield* listing.files.values;
    }
  }

  void clearAccount(String uid) {
    _byAccount.remove(uid);
  }

  void retainAccounts(Set<String> liveUids) {
    _byAccount.removeWhere((uid, _) => !liveUids.contains(uid));
  }

  void clear() {
    _byAccount.clear();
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
/// `cloudStorageProvider(uid)` and [browseFor], mapping missing/removed
/// accounts at the lookup boundary to [SourceErrorKind.notFound].
final cloudBrowseLookupProvider = Provider<CloudBrowseLookup>((ref) {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  return (uid) async {
    if (disposed) {
      throw const SourceError(SourceErrorKind.cancelled);
    }
    final done = Completer<StorageProvider>();
    final sub = ref.container.listen<AsyncValue<StorageProvider>>(
      cloudStorageProvider(uid),
      (_, next) {
        if (done.isCompleted) return;
        if (next.hasError) {
          done.completeError(next.error!, next.stackTrace);
        } else if (next.hasValue) {
          done.complete(next.requireValue);
        }
      },
      fireImmediately: true,
    );
    try {
      final storage = await done.future;
      return browseFor(storage, uid);
    } catch (error) {
      final unwrapped = error is ProviderException ? error.exception : error;
      if (unwrapped is SourceError) throw unwrapped;
      if (unwrapped is StateError) {
        throw const SourceError(SourceErrorKind.notFound);
      }
      rethrow;
    } finally {
      sub.close();
    }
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
final cloudBrowseTouchProvider = Provider<CloudBrowseTouch>((ref) {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  return (uid) async {
    if (disposed) return;
    await ref.read(cloudAccountRepositoryProvider).events.touch(uid);
  };
});

/// Reads live library folder keys for [uid] from [appDatabaseProvider].
final liveLibraryFolderKeysProvider = Provider<LiveLibraryFolderKeysLookup>((
  ref,
) {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  return (uid) async {
    if (disposed) return const <String>{};
    final db = ref.read(appDatabaseProvider);
    final account = await CloudAccountsQuery(db).find(uid);
    if (disposed || account == null || account.source.deletedAt != null) {
      return const <String>{};
    }
    final folders = await liveRemoteLibraryFolders(db, account.source.id);
    return {for (final folder in folders) folder.folderKey};
  };
});

/// Account-scoped lookup of local library artwork for a browse thumbnail
/// request before falling back to remote cover fetches.
final localLibraryCoverLookupProvider = Provider<LocalLibraryCoverLookup>((
  ref,
) {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  return (request) async {
    if (disposed) return null;
    final db = ref.read(appDatabaseProvider);
    final coverKey = await _resolveLocalCoverKey(db, request);
    if (disposed || coverKey == null || !isCoverKey(coverKey)) return null;
    try {
      final cacheRoot = ref.read(appPathsProvider).cacheDir.path;
      final preferFull = browseCoverSize(request.cardPx) > 300;
      final candidates = preferFull
          ? [
              songCoverFull(cacheRoot, coverKey),
              songCoverThumb(cacheRoot, coverKey),
            ]
          : [
              songCoverThumb(cacheRoot, coverKey),
              songCoverFull(cacheRoot, coverKey),
            ];
      for (final file in candidates) {
        if (file.existsSync()) {
          final bytes = await file.readAsBytes();
          if (disposed) return null;
          if (bytes.isNotEmpty) return bytes;
        }
      }
    } catch (_) {
      return null;
    }
    return null;
  };
});

Future<String?> _resolveLocalCoverKey(
  AppDatabase db,
  CloudBrowseCoverRequest request,
) async {
  final direct = request.localCoverKey;
  if (direct != null && isCoverKey(direct)) {
    return direct;
  }

  final hasLocators = request.trackLocators.isNotEmpty;
  final coverRef = request.coverRef?.trim();
  final hasCoverRef = coverRef != null && coverRef.isNotEmpty;
  final albumTitle = request.albumTitle?.trim();
  final hasAlbumTitle = albumTitle != null && albumTitle.isNotEmpty;
  if (!hasLocators && !hasCoverRef && !hasAlbumTitle) {
    return null;
  }

  final account = await CloudAccountsQuery(db).find(request.uid);
  if (account == null || account.source.deletedAt != null) return null;
  final sourceId = account.source.id;

  if (hasLocators) {
    final locators = <String>[];
    final seen = <String>{};
    for (final locator in request.trackLocators) {
      if (locator.isNotEmpty && seen.add(locator)) {
        locators.add(locator);
      }
    }
    for (
      var from = 0;
      from < locators.length;
      from += _localCoverLocatorChunk
    ) {
      final end = from + _localCoverLocatorChunk > locators.length
          ? locators.length
          : from + _localCoverLocatorChunk;
      final part = locators.sublist(from, end);
      final row = await db
          .customSelect(
            'SELECT cover_key FROM tracks '
            'WHERE source_id = ? AND cover_key IS NOT NULL '
            'AND locator IN (${List.filled(part.length, '?').join(', ')}) '
            'LIMIT 1',
            variables: [
              Variable<int>(sourceId),
              for (final locator in part) Variable<String>(locator),
            ],
            readsFrom: {db.tracks},
          )
          .getSingleOrNull();
      final key = row?.readNullable<String>('cover_key');
      if (key != null && isCoverKey(key)) return key;
    }
  }

  if (hasCoverRef) {
    final row = await db
        .customSelect(
          'SELECT t.cover_key FROM tracks t '
          'JOIN track_details td ON td.track_id = t.id '
          'WHERE t.source_id = ? AND t.cover_key IS NOT NULL '
          'AND td.cover_src = ? '
          'LIMIT 1',
          variables: [Variable<int>(sourceId), Variable<String>(coverRef)],
          readsFrom: {db.tracks, db.trackDetails},
        )
        .getSingleOrNull();
    final key = row?.readNullable<String>('cover_key');
    if (key != null && isCoverKey(key)) return key;
  }

  if (hasAlbumTitle) {
    final titleKey = groupKey(albumTitle);
    if (titleKey.isNotEmpty) {
      final albumArtist = request.albumArtist?.trim();
      final artistKey = albumArtist != null && albumArtist.isNotEmpty
          ? groupKey(albumArtist)
          : '';
      final row = artistKey.isNotEmpty
          ? await db
                .customSelect(
                  'SELECT cover_key FROM tracks '
                  'WHERE source_id = ? AND cover_key IS NOT NULL '
                  'AND (album_title_key = ? OR album_base_title_key = ?) '
                  'AND (album_artist_key = ? OR album_base_artist_key = ?) '
                  'LIMIT 1',
                  variables: [
                    Variable<int>(sourceId),
                    Variable<String>(titleKey),
                    Variable<String>(titleKey),
                    Variable<String>(artistKey),
                    Variable<String>(artistKey),
                  ],
                  readsFrom: {db.tracks},
                )
                .getSingleOrNull()
          : await db
                .customSelect(
                  'SELECT cover_key FROM tracks '
                  'WHERE source_id = ? AND cover_key IS NOT NULL '
                  'AND (album_title_key = ? OR album_base_title_key = ?) '
                  'LIMIT 1',
                  variables: [
                    Variable<int>(sourceId),
                    Variable<String>(titleKey),
                    Variable<String>(titleKey),
                  ],
                  readsFrom: {db.tracks},
                )
                .getSingleOrNull();
      final key = row?.readNullable<String>('cover_key');
      if (key != null && isCoverKey(key)) return key;
    }
  }

  return null;
}

/// Session-scoped LRU cache shared across cloud browse services.
final browseSessionCacheProvider = Provider<BrowseSessionCache>((ref) {
  final cache = BrowseSessionCache();
  ref.listen(cloudAccountsProvider, (_, next) {
    final accounts = next.value;
    if (accounts == null) return;
    cache.retainAccounts({for (final a in accounts) a.uid});
  });
  ref.onDispose(cache.clear);
  return cache;
});

/// Session-scoped LRU cache for interactive browse cover thumbnails.
final browseCoverCacheProvider = Provider<BrowseCoverCache>((ref) {
  final cost = ref.watch(networkCostProvider);
  final cache = BrowseCoverCache(networkCost: () => cost.current);
  ref.listen(cloudAccountsProvider, (_, next) {
    final accounts = next.value;
    if (accounts == null) return;
    cache.retainAccounts({for (final a in accounts) a.uid});
  });
  ref.onDispose(cache.clear);
  return cache;
});

/// Session-scoped registry of listed folder entries per account for local search.
final folderSessionEntriesProvider = Provider<FolderSessionEntries>((ref) {
  final entries = FolderSessionEntries();
  ref.listen(cloudAccountsProvider, (_, next) {
    final accounts = next.value;
    if (accounts == null) return;
    entries.retainAccounts({for (final a in accounts) a.uid});
  });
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
  Set<(String, String)>? seen,
  required CancelToken cancel,
});

/// Auto-disposed controller for one paginated cloud library list.
///
/// Cancels its active [CancelToken] on dispose and whenever the viewed account
/// switches, reloading from page 1 for the new account. Owns the traversal's
/// deduplication seen-set so it is reset on refresh and released on dispose.
final class CloudPagedListController<T>
    extends Notifier<CloudPagedListState<T>> {
  CloudPagedListController(this.kind, this._load);

  final String kind;
  final _LibraryPageLoader<T> _load;

  CancelToken? _activeCancel;
  int _requestGen = 0;
  bool _disposed = false;
  Set<(String, String)> _seen = <(String, String)>{};

  @override
  CloudPagedListState<T> build() {
    _disposed = false;
    _seen = <(String, String)>{};
    final uid = ref.watch(viewedCloudAccountUidProvider(kind));
    final service = ref.watch(libraryBrowseServiceProvider(kind));
    ref.onDispose(() {
      _disposed = true;
      _cancelInFlight();
      _seen.clear();
    });
    if (uid == null) {
      return const CloudPagedListState();
    }
    unawaited(_fetchFirst(service, uid, refresh: false));
    return CloudPagedListState<T>(accountUid: uid, loading: true);
  }

  Future<void> refresh() {
    if (_disposed) return Future.value();
    final uid = state.accountUid;
    if (uid == null) return Future.value();
    final service = ref.read(libraryBrowseServiceProvider(kind));
    return _fetchFirst(service, uid, refresh: true);
  }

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
    final service = ref.read(libraryBrowseServiceProvider(kind));
    final gen = ++_requestGen;
    final token = _startToken();
    final nextSeen = Set<(String, String)>.of(_seen);
    state = CloudPagedListState<T>(
      accountUid: uid,
      items: current.items,
      nextPageToken: nextToken,
      loadingMore: true,
    );
    try {
      final result = await _load(
        service,
        uid,
        pageToken: nextToken,
        refresh: false,
        seen: nextSeen,
        cancel: token,
      );
      if (_disposed || gen != _requestGen) return;
      switch (result) {
        case BrowseItems(:final value):
          _seen = nextSeen;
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
    } catch (error) {
      if (_disposed || gen != _requestGen) return;
      state = CloudPagedListState<T>(
        accountUid: uid,
        items: current.items,
        nextPageToken: nextToken,
        error: _safeError(error),
      );
    } finally {
      _clearToken(token);
    }
  }

  Future<void> _fetchFirst(
    LibraryBrowseService service,
    String uid, {
    required bool refresh,
  }) async {
    final gen = ++_requestGen;
    final token = _startToken();
    final nextSeen = <(String, String)>{};
    if (refresh) {
      state = CloudPagedListState<T>(
        accountUid: uid,
        items: state.items,
        nextPageToken: state.nextPageToken,
        loading: true,
      );
    }
    try {
      final result = await _load(
        service,
        uid,
        pageToken: null,
        refresh: refresh,
        seen: nextSeen,
        cancel: token,
      );
      if (_disposed || gen != _requestGen) return;
      switch (result) {
        case BrowseItems(:final value):
          _seen = nextSeen;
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
    } catch (error) {
      if (_disposed || gen != _requestGen) return;
      state = CloudPagedListState<T>(accountUid: uid, error: _safeError(error));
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

final cloudNewestAlbumsProvider = NotifierProvider.autoDispose
    .family<
      CloudPagedListController<CloudAlbumCard>,
      CloudPagedListState<CloudAlbumCard>,
      String
    >(
      (kind) => CloudPagedListController<CloudAlbumCard>(
        kind,
        (service, uid, {pageToken, refresh = false, seen, required cancel}) =>
            service.newest(
              uid,
              pageToken: pageToken,
              refresh: refresh,
              seen: seen,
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
        (service, uid, {pageToken, refresh = false, seen, required cancel}) =>
            service.albums(
              uid,
              pageToken: pageToken,
              refresh: refresh,
              seen: seen,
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
        (service, uid, {pageToken, refresh = false, seen, required cancel}) =>
            service.artists(
              uid,
              pageToken: pageToken,
              refresh: refresh,
              seen: seen,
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
        (service, uid, {pageToken, refresh = false, seen, required cancel}) =>
            service.playlists(
              uid,
              pageToken: pageToken,
              refresh: refresh,
              seen: seen,
              cancel: cancel,
            ),
      ),
    );

typedef _DetailLoader<T> = Future<BrowseResult<T>> Function(
  LibraryBrowseService service,
  String uid,
  String id, {
  bool refresh,
  required CancelToken cancel,
});

typedef _DetailInvalidator = void Function(
  LibraryBrowseService service,
  String uid,
  String id,
);

/// Auto-disposed controller for a cloud library detail screen (album, artist,
/// or playlist). Exposes [refresh] to invalidate the cached service entry and
/// fetch fresh data from the server.
final class CloudDetailController<T> extends AsyncNotifier<BrowseResult<T>?> {
  CloudDetailController(this.arg, this._load, this._invalidate);

  final CloudDetailArgs arg;
  final _DetailLoader<T> _load;
  final _DetailInvalidator _invalidate;

  CancelToken? _activeCancel;
  int _requestGen = 0;
  bool _disposed = false;
  String? _accountUid;

  @override
  Future<BrowseResult<T>?> build() async {
    _disposed = false;
    final uid = ref.watch(viewedCloudAccountUidProvider(arg.kind));
    _accountUid = uid;
    final service = ref.watch(libraryBrowseServiceProvider(arg.kind));
    ref.onDispose(() {
      _disposed = true;
      _cancelInFlight();
    });
    if (uid == null) return null;
    final gen = ++_requestGen;
    final token = _startToken();
    try {
      return await _load(service, uid, arg.id, refresh: false, cancel: token);
    } catch (error) {
      if (_disposed || gen != _requestGen) {
        return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
      }
      return BrowseFailure(_safeError(error));
    } finally {
      _clearToken(token);
    }
  }

  /// Invalidates the corresponding service cache key and fetches fresh detail
  /// data for the currently viewed account.
  Future<void> refresh() async {
    if (_disposed) return;
    final uid = _accountUid;
    if (uid == null) return;
    final service = ref.read(libraryBrowseServiceProvider(arg.kind));
    _invalidate(service, uid, arg.id);
    final gen = ++_requestGen;
    final token = _startToken();
    state = const AsyncValue.loading();
    try {
      final result = await _load(
        service,
        uid,
        arg.id,
        refresh: true,
        cancel: token,
      );
      if (_disposed || gen != _requestGen) return;
      state = AsyncValue.data(result);
    } catch (error) {
      if (_disposed || gen != _requestGen) return;
      state = AsyncValue.data(BrowseFailure(_safeError(error)));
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

/// Auto-disposed album detail provider; cancels its [CancelToken] on dispose,
/// reloads when the viewed account changes, and exposes `.notifier.refresh()`.
final cloudAlbumDetailProvider = AsyncNotifierProvider.autoDispose
    .family<
      CloudDetailController<CloudAlbumDetail>,
      BrowseResult<CloudAlbumDetail>?,
      CloudDetailArgs
    >(
      (arg) => CloudDetailController<CloudAlbumDetail>(
        arg,
        (service, uid, id, {refresh = false, required cancel}) =>
            service.album(uid, id, refresh: refresh, cancel: cancel),
        (service, uid, id) => service.invalidateAlbum(uid, id),
      ),
    );

/// Auto-disposed artist detail provider; cancels its [CancelToken] on dispose,
/// reloads when the viewed account changes, and exposes `.notifier.refresh()`.
final cloudArtistDetailProvider = AsyncNotifierProvider.autoDispose
    .family<
      CloudDetailController<CloudArtistDetail>,
      BrowseResult<CloudArtistDetail>?,
      CloudDetailArgs
    >(
      (arg) => CloudDetailController<CloudArtistDetail>(
        arg,
        (service, uid, id, {refresh = false, required cancel}) =>
            service.artist(uid, id, refresh: refresh, cancel: cancel),
        (service, uid, id) => service.invalidateArtist(uid, id),
      ),
    );

/// Auto-disposed playlist detail provider; cancels its [CancelToken] on
/// dispose, reloads when the viewed account changes, and exposes
/// `.notifier.refresh()`.
final cloudPlaylistDetailProvider = AsyncNotifierProvider.autoDispose
    .family<
      CloudDetailController<CloudPlaylistDetail>,
      BrowseResult<CloudPlaylistDetail>?,
      CloudDetailArgs
    >(
      (arg) => CloudDetailController<CloudPlaylistDetail>(
        arg,
        (service, uid, id, {refresh = false, required cancel}) =>
            service.playlist(uid, id, refresh: refresh, cancel: cancel),
        (service, uid, id) => service.invalidatePlaylist(uid, id),
      ),
    );

/// Auto-disposed cover thumbnail provider scoped to the viewed account of
/// `arg.kind`. Checks account-scoped local library artwork first, then runs
/// remote misses (including lookup) through [accountBrowseRunnerProvider].
final cloudBrowseCoverProvider = FutureProvider.autoDispose
    .family<Uint8List?, CloudBrowseCoverRequest>((ref, arg) async {
      final viewedUid = ref.watch(viewedCloudAccountUidProvider(arg.kind));
      if (viewedUid == null || viewedUid != arg.uid) return null;
      final runner = ref.watch(accountBrowseRunnerProvider(arg.kind));
      final cache = ref.watch(browseCoverCacheProvider);
      final lookup = ref.watch(cloudBrowseLookupProvider);
      final localArtwork = ref.watch(localLibraryCoverLookupProvider);
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      return cache.fetchWithRunner(
        uid: arg.uid,
        coverRef: arg.coverRef,
        cardPx: arg.cardPx,
        runner: runner,
        browseFor: (uid) async {
          final adapter = await lookup(uid);
          return adapter is LibraryCloudBrowse ? adapter : null;
        },
        loadLocal: () => localArtwork(arg),
        cancel: cancel,
      );
    });

SourceError _safeError(Object error) =>
    error is SourceError ? error : const SourceError(SourceErrorKind.protocol);
