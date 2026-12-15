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

/// Browses a structured cloud music library (e.g. Subsonic) on the viewed
/// account, keeping server order, deduplicating cards across pages, caching
/// session results and touching the account only when content is opened.
final class LibraryBrowseService {
  LibraryBrowseService({
    required this._runner,
    required this._cache,
    required this._browseFor,
    required this._touch,
  });

  static const String cacheKind = 'library';

  final AccountBrowseRunner _runner;
  final BrowseSessionCache _cache;
  final FutureOr<LibraryCloudBrowse?> Function(String uid) _browseFor;
  final FutureOr<void> Function(String uid) _touch;
  final _seenByList = <(String, String), Set<(String, String)>>{};

  Future<BrowseResult<BrowsePage<CloudAlbumCard>>> newest(
    String uid, {
    String? pageToken,
    bool refresh = false,
    required CancelToken cancel,
  }) => _listPage<CloudAlbumCard>(
    uid: uid,
    listKind: 'newest',
    pageToken: pageToken,
    refresh: refresh,
    cancel: cancel,
    keyOf: (card) => _cardKey(uid, card.accountUid, card.id),
    fetch: (browse, token) =>
        browse.newest(pageToken: pageToken, cancel: token),
  );

  Future<BrowseResult<BrowsePage<CloudAlbumCard>>> albums(
    String uid, {
    String? pageToken,
    bool refresh = false,
    required CancelToken cancel,
  }) => _listPage<CloudAlbumCard>(
    uid: uid,
    listKind: 'albums',
    pageToken: pageToken,
    refresh: refresh,
    cancel: cancel,
    keyOf: (card) => _cardKey(uid, card.accountUid, card.id),
    fetch: (browse, token) =>
        browse.albums(pageToken: pageToken, cancel: token),
  );

  Future<BrowseResult<BrowsePage<CloudArtistCard>>> artists(
    String uid, {
    String? pageToken,
    bool refresh = false,
    required CancelToken cancel,
  }) => _listPage<CloudArtistCard>(
    uid: uid,
    listKind: 'artists',
    pageToken: pageToken,
    refresh: refresh,
    cancel: cancel,
    keyOf: (card) => _cardKey(uid, card.accountUid, card.id),
    fetch: (browse, token) =>
        browse.artists(pageToken: pageToken, cancel: token),
  );

  Future<BrowseResult<BrowsePage<CloudPlaylistCard>>> playlists(
    String uid, {
    String? pageToken,
    bool refresh = false,
    required CancelToken cancel,
  }) => _listPage<CloudPlaylistCard>(
    uid: uid,
    listKind: 'playlists',
    pageToken: pageToken,
    refresh: refresh,
    cancel: cancel,
    keyOf: (card) => _cardKey(uid, card.accountUid, card.id),
    fetch: (browse, token) =>
        browse.playlists(pageToken: pageToken, cancel: token),
  );

  Future<BrowseResult<CloudAlbumDetail>> album(
    String uid,
    String id, {
    bool refresh = false,
    required CancelToken cancel,
  }) => _detail<CloudAlbumDetail>(
    uid: uid,
    cacheKey: 'album:$id',
    refresh: refresh,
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
    cacheKey: 'artist:$id',
    refresh: refresh,
    cancel: cancel,
    fetch: (browse, token) => browse.artist(id, cancel: token),
  );

  Future<BrowseResult<CloudPlaylistDetail>> playlist(
    String uid,
    String id, {
    bool refresh = false,
    required CancelToken cancel,
  }) => _detail<CloudPlaylistDetail>(
    uid: uid,
    cacheKey: 'playlist:$id',
    refresh: refresh,
    cancel: cancel,
    fetch: (browse, token) => browse.playlist(id, cancel: token),
  );

  Future<BrowseResult<CloudLibrarySearchResult>> search(
    String uid,
    String query, {
    String? pageToken,
    required CancelToken cancel,
  }) => _runner.run<CloudLibrarySearchResult>(uid, (token) async {
    final browse = await _browseFor(uid);
    if (browse == null) {
      return const Err(SourceError(SourceErrorKind.notThisProtocol));
    }
    return browse.search(query, pageToken: pageToken, cancel: token);
  }, cancel: cancel);

  Future<BrowseResult<BrowsePage<T>>> _listPage<T>({
    required String uid,
    required String listKind,
    required String? pageToken,
    required bool refresh,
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
    _runner.setViewedAccount(uid);
    if (_runner.isNeedsLogin(uid)) {
      return const BrowseFailure(SourceError(SourceErrorKind.authFailed));
    }

    final cacheKey = '$listKind:${pageToken ?? ''}';
    if (refresh) {
      _cache.invalidate(cacheKind, uid, cacheKey);
      if (pageToken == null) {
        _seenByList.remove((uid, listKind));
      }
    }

    final cached = _cache.get<BrowsePage<T>>(cacheKind, uid, cacheKey);
    if (cached != null) {
      _recordSeen(uid, listKind, pageToken == null, cached.items, keyOf);
      return BrowseItems(cached);
    }

    final result = await _runner.run<BrowsePage<T>>(uid, (token) async {
      final browse = await _browseFor(uid);
      if (browse == null) {
        return const Err(SourceError(SourceErrorKind.notThisProtocol));
      }
      return fetch(browse, token);
    }, cancel: cancel);

    switch (result) {
      case BrowseItems(:final value):
        final seen = pageToken == null
            ? (_seenByList[(uid, listKind)] = <(String, String)>{})
            : _seenByList.putIfAbsent((
                uid,
                listKind,
              ), () => <(String, String)>{});
        final deduped = <T>[
          for (final item in value.items)
            if (seen.add(keyOf(item))) item,
        ];
        final page = BrowsePage<T>(
          items: deduped,
          nextPageToken: value.nextPageToken,
        );
        _cache.put(cacheKind, uid, cacheKey, page);
        return BrowseItems(page);
      case BrowseFailure<BrowsePage<T>>() || BrowseOffline<BrowsePage<T>>():
        return result;
    }
  }

  Future<BrowseResult<T>> _detail<T extends Object>({
    required String uid,
    required String cacheKey,
    required bool refresh,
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
    _runner.setViewedAccount(uid);
    if (_runner.isNeedsLogin(uid)) {
      return const BrowseFailure(SourceError(SourceErrorKind.authFailed));
    }

    if (refresh) {
      _cache.invalidate(cacheKind, uid, cacheKey);
    }

    final cached = _cache.get<T>(cacheKind, uid, cacheKey);
    if (cached != null) {
      await _touch(uid);
      return BrowseItems(cached);
    }

    final result = await _runner.run<T>(uid, (token) async {
      final browse = await _browseFor(uid);
      if (browse == null) {
        return const Err(SourceError(SourceErrorKind.notThisProtocol));
      }
      return fetch(browse, token);
    }, cancel: cancel);

    switch (result) {
      case BrowseItems(:final value):
        _cache.put(cacheKind, uid, cacheKey, value);
        await _touch(uid);
        return BrowseItems(value);
      case BrowseFailure<T>() || BrowseOffline<T>():
        return result;
    }
  }

  void _recordSeen<T>(
    String uid,
    String listKind,
    bool reset,
    List<T> items,
    (String, String) Function(T item) keyOf,
  ) {
    final seen = reset
        ? (_seenByList[(uid, listKind)] = <(String, String)>{})
        : _seenByList.putIfAbsent((uid, listKind), () => <(String, String)>{});
    for (final item in items) {
      seen.add(keyOf(item));
    }
  }
}

(String, String) _cardKey(String uid, String cardAccountUid, String id) =>
    (cardAccountUid.isEmpty ? uid : cardAccountUid, id);
