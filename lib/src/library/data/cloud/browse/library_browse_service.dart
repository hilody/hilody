import 'dart:async';

import '../../../../foundation/async/cancel_token.dart';
import '../../../../foundation/result.dart';
import '../../../../storage/domain/cloud/browse/browse_page.dart';
import '../../../../storage/domain/cloud/browse/cloud_cards.dart';
import '../../../../storage/domain/cloud/browse/library_cloud_browse.dart';
import '../../../../storage/domain/cloud/source_error.dart';
import '../../../domain/cloud/browse/browse_result.dart';
import 'account_browse_runner.dart';
import 'browse_session_cache.dart';

typedef _LibraryPageKey = ({String listKind, String? pageToken});
typedef _LibraryDetailKey = ({String detailKind, String id});
typedef _CachedLibraryPage<T> = ({int generation, BrowsePage<T> page});

/// Browses a structured cloud music library (e.g. Subsonic) on the viewed
/// account, keeping server order, caching raw session pages/details and
/// touching the account only when content is opened.
final class LibraryBrowseService {
  LibraryBrowseService({
    required this._runner,
    required this._cache,
    required this._browseFor,
    required this._touch,
    DateTime Function()? now,
    this.backgroundRefreshCooldown = defaultBackgroundRefreshCooldown,
  }) : _now = now ?? DateTime.now {
    _removeCacheListener = _cache.addRemovalListener(
      cacheKind,
      _onCacheEntryRemoved,
    );
  }

  static const String cacheKind = 'library';
  static const Duration defaultBackgroundRefreshCooldown = Duration(
    seconds: 30,
  );

  final AccountBrowseRunner _runner;
  final BrowseSessionCache _cache;
  final FutureOr<LibraryCloudBrowse?> Function(String uid, CancelToken cancel)
  _browseFor;
  final FutureOr<void> Function(String uid) _touch;
  final DateTime Function() _now;
  final Duration backgroundRefreshCooldown;
  final _pageGenerations = <(String, String), int>{};
  final _pendingFirstPageGen = <(String, String), int>{};
  final _pendingPageOps = <(String, String), int>{};
  final _detailFetchedAt = <(String, _LibraryDetailKey), DateTime>{};
  final _detailBgAttemptAt = <(String, _LibraryDetailKey), DateTime>{};
  int _nextPageGen = 0;
  late final void Function() _removeCacheListener;

  /// Number of live `(uid, listKind)` page generations currently tracked.
  int get trackedGenerationCount => _pageGenerations.length;

  /// Releases cache removal listeners and tracked generation metadata.
  void dispose() {
    _removeCacheListener();
    _pageGenerations.clear();
    _pendingFirstPageGen.clear();
    _pendingPageOps.clear();
    _detailFetchedAt.clear();
    _detailBgAttemptAt.clear();
  }

  Future<BrowseResult<BrowsePage<CloudAlbumCard>>> newest(
    String uid, {
    String? pageToken,
    bool refresh = false,
    Set<(String, String)>? seen,
    required CancelToken cancel,
  }) => _listPage<CloudAlbumCard>(
    uid: uid,
    listKind: 'newest',
    pageToken: pageToken,
    refresh: refresh,
    seen: seen,
    cancel: cancel,
    keyOf: (card) => _cardKey(uid, card.accountUid, card.id),
    fetch: (browse, token) =>
        browse.newest(pageToken: pageToken, cancel: token),
  );

  Future<BrowseResult<BrowsePage<CloudAlbumCard>>> albums(
    String uid, {
    String? pageToken,
    bool refresh = false,
    Set<(String, String)>? seen,
    required CancelToken cancel,
  }) => _listPage<CloudAlbumCard>(
    uid: uid,
    listKind: 'albums',
    pageToken: pageToken,
    refresh: refresh,
    seen: seen,
    cancel: cancel,
    keyOf: (card) => _cardKey(uid, card.accountUid, card.id),
    fetch: (browse, token) =>
        browse.albums(pageToken: pageToken, cancel: token),
  );

  Future<BrowseResult<BrowsePage<CloudArtistCard>>> artists(
    String uid, {
    String? pageToken,
    bool refresh = false,
    Set<(String, String)>? seen,
    required CancelToken cancel,
  }) => _listPage<CloudArtistCard>(
    uid: uid,
    listKind: 'artists',
    pageToken: pageToken,
    refresh: refresh,
    seen: seen,
    cancel: cancel,
    keyOf: (card) => _cardKey(uid, card.accountUid, card.id),
    fetch: (browse, token) =>
        browse.artists(pageToken: pageToken, cancel: token),
  );

  Future<BrowseResult<BrowsePage<CloudPlaylistCard>>> playlists(
    String uid, {
    String? pageToken,
    bool refresh = false,
    Set<(String, String)>? seen,
    required CancelToken cancel,
  }) => _listPage<CloudPlaylistCard>(
    uid: uid,
    listKind: 'playlists',
    pageToken: pageToken,
    refresh: refresh,
    seen: seen,
    cancel: cancel,
    keyOf: (card) => _cardKey(uid, card.accountUid, card.id),
    fetch: (browse, token) =>
        browse.playlists(pageToken: pageToken, cancel: token),
  );

  Future<BrowseResult<CloudAlbumDetail>> album(
    String uid,
    String id, {
    bool refresh = false,
    bool revalidate = false,
    required CancelToken cancel,
  }) => _detail<CloudAlbumDetail>(
    uid: uid,
    cacheKey: (detailKind: 'album', id: id),
    refresh: refresh,
    revalidate: revalidate,
    cancel: cancel,
    fetch: (browse, token) => browse.album(id, cancel: token),
  );

  Future<BrowseResult<CloudArtistDetail>> artist(
    String uid,
    String id, {
    bool refresh = false,
    required CancelToken cancel,
  }) => _detail<CloudArtistDetail>(
    uid: uid,
    cacheKey: (detailKind: 'artist', id: id),
    refresh: refresh,
    cancel: cancel,
    fetch: (browse, token) => browse.artist(id, cancel: token),
  );

  Future<BrowseResult<CloudPlaylistDetail>> playlist(
    String uid,
    String id, {
    bool refresh = false,
    bool revalidate = false,
    required CancelToken cancel,
  }) => _detail<CloudPlaylistDetail>(
    uid: uid,
    cacheKey: (detailKind: 'playlist', id: id),
    refresh: refresh,
    revalidate: revalidate,
    cancel: cancel,
    fetch: (browse, token) => browse.playlist(id, cancel: token),
  );

  /// True when the album detail for `(uid, id)` is currently in the session cache.
  bool hasCachedAlbum(String uid, String id) => _cache.hasEntryWhere(
    cacheKind,
    uid,
    (key) => key == (detailKind: 'album', id: id),
  );

  /// True when the playlist detail for `(uid, id)` is currently in the session cache.
  bool hasCachedPlaylist(String uid, String id) => _cache.hasEntryWhere(
    cacheKind,
    uid,
    (key) => key == (detailKind: 'playlist', id: id),
  );

  /// True when the cached album detail for `(uid, id)` is past
  /// [backgroundRefreshCooldown] and eligible for background revalidation.
  bool canBackgroundRefreshAlbum(String uid, String id) =>
      _canBackgroundRefreshDetail(uid, (detailKind: 'album', id: id));

  /// True when the cached playlist detail for `(uid, id)` is past
  /// [backgroundRefreshCooldown] and eligible for background revalidation.
  bool canBackgroundRefreshPlaylist(String uid, String id) =>
      _canBackgroundRefreshDetail(uid, (detailKind: 'playlist', id: id));

  /// Invalidates the cached album detail for `(uid, id)`.
  void invalidateAlbum(String uid, String id) =>
      _cache.invalidate(cacheKind, uid, (detailKind: 'album', id: id));

  /// Invalidates the cached artist detail for `(uid, id)`.
  void invalidateArtist(String uid, String id) =>
      _cache.invalidate(cacheKind, uid, (detailKind: 'artist', id: id));

  /// Invalidates the cached playlist detail for `(uid, id)`.
  void invalidatePlaylist(String uid, String id) =>
      _cache.invalidate(cacheKind, uid, (detailKind: 'playlist', id: id));

  Future<BrowseResult<CloudLibrarySearchResult>> search(
    String uid,
    String query, {
    String? pageToken,
    required CancelToken cancel,
  }) async {
    if (cancel.isCancelled) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    final gen = _runner.activeGenerationFor(uid);
    if (gen == null) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    if (_runner.isNeedsLogin(uid)) {
      return const BrowseFailure(SourceError(SourceErrorKind.authFailed));
    }

    final result = await _runner.run<CloudLibrarySearchResult>(
      uid,
      (token) async {
        final browse = await _browseFor(uid, token);
        final blocked = _runner.checkBeforeDispatch(uid, gen, token);
        if (blocked != null) return Err(blocked);
        if (browse == null) {
          return const Err(SourceError(SourceErrorKind.notThisProtocol));
        }
        return browse.search(query, pageToken: pageToken, cancel: token);
      },
      cancel: cancel,
      expectedGeneration: gen,
    );
    if (result is BrowseItems<CloudLibrarySearchResult> &&
        _isStale(uid, gen, cancel)) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    return result;
  }

  bool _isStale(String uid, int generation, CancelToken cancel) =>
      cancel.isCancelled || !_runner.isActive(uid, generation);

  void _onCacheEntryRemoved(String uid, Object call) {
    if (call is _LibraryPageKey) {
      _pruneGenerationIfUnused((uid, call.listKind));
    } else if (call is _LibraryDetailKey) {
      _detailFetchedAt.remove((uid, call));
      _detailBgAttemptAt.remove((uid, call));
    }
  }

  bool _canBackgroundRefreshDetail(String uid, _LibraryDetailKey cacheKey) {
    final hasCached = _cache.hasEntryWhere(
      cacheKind,
      uid,
      (key) => key == cacheKey,
    );
    if (!hasCached) return false;
    final key = (uid, cacheKey);
    final fetchedAt = _detailFetchedAt[key];
    final attemptAt = _detailBgAttemptAt[key];
    final last = switch ((fetchedAt, attemptAt)) {
      (final f?, final a?) => f.isAfter(a) ? f : a,
      (final f?, null) => f,
      (null, final a?) => a,
      (null, null) => null,
    };
    if (last == null) return true;
    return _now().difference(last) >= backgroundRefreshCooldown;
  }

  void _beginPageOp((String, String) genKey) {
    _pendingPageOps[genKey] = (_pendingPageOps[genKey] ?? 0) + 1;
  }

  void _endPageOp((String, String) genKey) {
    final remaining = (_pendingPageOps[genKey] ?? 0) - 1;
    if (remaining <= 0) {
      _pendingPageOps.remove(genKey);
    } else {
      _pendingPageOps[genKey] = remaining;
    }
    _pruneGenerationIfUnused(genKey);
  }

  void _pruneGenerationIfUnused((String, String) genKey) {
    if ((_pendingPageOps[genKey] ?? 0) > 0) return;
    final hasCached = _cache.hasEntryWhere(
      cacheKind,
      genKey.$1,
      (key) => key is _LibraryPageKey && key.listKind == genKey.$2,
    );
    if (!hasCached) {
      _pageGenerations.remove(genKey);
    }
  }

  Future<BrowseResult<BrowsePage<T>>> _listPage<T>({
    required String uid,
    required String listKind,
    required String? pageToken,
    required bool refresh,
    required Set<(String, String)>? seen,
    required CancelToken cancel,
    required (String, String) Function(T item) keyOf,
    required Future<Result<BrowsePage<T>, SourceError>> Function(
      LibraryCloudBrowse browse,
      CancelToken token,
    )
    fetch,
  }) async {
    if (cancel.isCancelled) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    final gen = _runner.activeGenerationFor(uid);
    if (gen == null) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    if (_runner.isNeedsLogin(uid)) {
      return const BrowseFailure(SourceError(SourceErrorKind.authFailed));
    }

    final _LibraryPageKey cacheKey = (listKind: listKind, pageToken: pageToken);
    final listGenKey = (uid, listKind);
    if (pageToken != null && _pendingFirstPageGen.containsKey(listGenKey)) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    int? reservedFirstPageGen;
    _beginPageOp(listGenKey);
    try {
      if (refresh) {
        if (pageToken == null) {
          _cache.invalidateWhere(
            cacheKind,
            uid,
            (key) => key is _LibraryPageKey && key.listKind == listKind,
          );
        } else {
          _cache.invalidate(cacheKind, uid, cacheKey);
        }
      } else {
        final currentGen = _pageGenerations[listGenKey];
        final cached = _cache.get<_CachedLibraryPage<T>>(
          cacheKind,
          uid,
          cacheKey,
        );
        if (cached != null &&
            currentGen != null &&
            cached.generation == currentGen) {
          return BrowseItems(
            _dedupePage(cached.page, seen: seen, keyOf: keyOf),
          );
        }
      }

      final int startGen;
      if (pageToken == null) {
        startGen = ++_nextPageGen;
        _pageGenerations[listGenKey] = startGen;
        _pendingFirstPageGen[listGenKey] = startGen;
        reservedFirstPageGen = startGen;
      } else {
        startGen = _pageGenerations.putIfAbsent(
          listGenKey,
          () => ++_nextPageGen,
        );
      }

      final result = await _runner.run<BrowsePage<T>>(
        uid,
        (token) async {
          final browse = await _browseFor(uid, token);
          final blocked = _runner.checkBeforeDispatch(uid, gen, token);
          if (blocked != null) return Err(blocked);
          if (browse == null) {
            return const Err(SourceError(SourceErrorKind.notThisProtocol));
          }
          return fetch(browse, token);
        },
        cancel: cancel,
        expectedGeneration: gen,
      );

      switch (result) {
        case BrowseItems(:final value):
          if (_isStale(uid, gen, cancel) ||
              _pageGenerations[listGenKey] != startGen) {
            return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
          }
          if (pageToken == null) {
            _cache.invalidateWhere(
              cacheKind,
              uid,
              (key) => key is _LibraryPageKey && key.listKind == listKind,
            );
          }
          _cache.put<_CachedLibraryPage<T>>(cacheKind, uid, cacheKey, (
            generation: startGen,
            page: value,
          ));
          return BrowseItems(_dedupePage(value, seen: seen, keyOf: keyOf));
        case BrowseFailure<BrowsePage<T>>() || BrowseOffline<BrowsePage<T>>():
          return result;
      }
    } finally {
      if (reservedFirstPageGen != null &&
          _pendingFirstPageGen[listGenKey] == reservedFirstPageGen) {
        _pendingFirstPageGen.remove(listGenKey);
      }
      _endPageOp(listGenKey);
    }
  }

  Future<BrowseResult<T>> _detail<T extends Object>({
    required String uid,
    required _LibraryDetailKey cacheKey,
    required bool refresh,
    bool revalidate = false,
    required CancelToken cancel,
    required Future<Result<T, SourceError>> Function(
      LibraryCloudBrowse browse,
      CancelToken token,
    )
    fetch,
  }) async {
    if (cancel.isCancelled) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    final gen = _runner.activeGenerationFor(uid);
    if (gen == null) {
      return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
    }
    if (_runner.isNeedsLogin(uid)) {
      return const BrowseFailure(SourceError(SourceErrorKind.authFailed));
    }

    if (refresh && !revalidate) {
      _cache.invalidate(cacheKind, uid, cacheKey);
    }

    if (!revalidate) {
      final cached = _cache.get<T>(cacheKind, uid, cacheKey);
      if (cached != null) {
        if (_isStale(uid, gen, cancel)) {
          return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
        }
        await _touch(uid);
        if (_isStale(uid, gen, cancel)) {
          return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
        }
        return BrowseItems(cached);
      }
    } else {
      _detailBgAttemptAt[(uid, cacheKey)] = _now();
    }

    final result = await _runner.run<T>(
      uid,
      (token) async {
        final browse = await _browseFor(uid, token);
        final blocked = _runner.checkBeforeDispatch(uid, gen, token);
        if (blocked != null) return Err(blocked);
        if (browse == null) {
          return const Err(SourceError(SourceErrorKind.notThisProtocol));
        }
        return fetch(browse, token);
      },
      cancel: cancel,
      expectedGeneration: gen,
    );

    switch (result) {
      case BrowseItems(:final value):
        if (_isStale(uid, gen, cancel)) {
          return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
        }
        _cache.put(cacheKind, uid, cacheKey, value);
        _detailFetchedAt[(uid, cacheKey)] = _now();
        if (_isStale(uid, gen, cancel)) {
          return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
        }
        await _touch(uid);
        if (_isStale(uid, gen, cancel)) {
          return const BrowseFailure(SourceError(SourceErrorKind.cancelled));
        }
        return BrowseItems(value);
      case BrowseFailure<T>() || BrowseOffline<T>():
        return result;
    }
  }

  BrowsePage<T> _dedupePage<T>(
    BrowsePage<T> raw, {
    required Set<(String, String)>? seen,
    required (String, String) Function(T item) keyOf,
  }) {
    final target = seen ?? <(String, String)>{};
    final deduped = <T>[
      for (final item in raw.items)
        if (target.add(keyOf(item))) item,
    ];
    return BrowsePage<T>(items: deduped, nextPageToken: raw.nextPageToken);
  }
}

(String, String) _cardKey(String uid, String cardAccountUid, String id) =>
    (cardAccountUid.isEmpty ? uid : cardAccountUid, id);
