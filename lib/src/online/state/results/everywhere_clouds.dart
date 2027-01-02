import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../extension/state/extension_providers.dart';
import '../../../library/domain/cloud/browse/browse_result.dart';
import '../../../library/state/cloud/browse/cloud_search_controller.dart';
import '../../../library/state/cloud/cloud_account_states_impl.dart';
import '../../domain/failure/online_failure.dart';
import '../../domain/results/result_kind.dart';
import '../../domain/results/result_order.dart';
import '../../domain/results/search_hit.dart';
import '../../domain/results/search_place.dart';
import '../cloud/cloud_account_search.dart';
import 'everywhere_view.dart';

/// Most accounts asking a server for a library at once. They are the user's
/// own servers, often one small machine at home, and a phone has a few
/// connections to spare; folder accounts search the device and do not count.
// shortcut: a source of folders that searches its server starts at once too.
const everywhereMaxCloudRuns = 3;

/// A 5xx is a server, or the proxy before it, that is down or busy: it did not
/// answer, whatever kind the source gave it.
OnlineFailure _failureOf(SourceError? error) =>
    OnlineFailure(switch ((error?.statusCode ?? 0) >= 500
    ? SourceErrorKind.unreachable
    : error?.kind) {
      // No error is the state of a device that is offline.
      null || SourceErrorKind.offline => OnlineFailureKind.network,
      SourceErrorKind.authFailed ||
      SourceErrorKind.authUnsupported => OnlineFailureKind.authFailed,
      SourceErrorKind.rateLimited => OnlineFailureKind.rateLimited,
      SourceErrorKind.timeout => OnlineFailureKind.timeout,
      SourceErrorKind.notThisProtocol ||
      SourceErrorKind.protocol => OnlineFailureKind.invalidOutput,
      SourceErrorKind.unreachable ||
      SourceErrorKind.notFound ||
      SourceErrorKind.cancelled => OnlineFailureKind.server,
    }, retryAfter: error?.retryAfter);

BrowsedFile _unlisted(BrowsedFile file) {
  final item = file.item;
  if (!item.listedCover) return file;
  return BrowsedFile(
    item: CloudSongItem(
      accountUid: item.accountUid,
      locator: item.locator,
      relPath: item.relPath,
      revision: item.revision,
      serverTags: item.serverTags,
      sizeBytes: item.sizeBytes,
      lrcLocator: item.lrcLocator,
      lrcRevision: item.lrcRevision,
      coverLocator: item.coverLocator,
      coverRevision: item.coverRevision,
      sidecarsListed: item.sidecarsListed,
      listedTitle: item.listedTitle,
      listedArtist: item.listedArtist,
      listedDuration: item.listedDuration,
    ),
    title: file.title,
    artist: file.artist,
    durationMs: file.durationMs,
    coverKey: file.coverKey,
    hasReadTags: file.hasReadTags,
  );
}

/// The searches of the cloud accounts as places of the search of every place,
/// next to [EverywhereSources] and apart from its limit: a cloud account never
/// takes the turn of a plugin.
class EverywhereClouds {
  EverywhereClouds(this._ref, this._query, this._changed);

  final Ref _ref;
  final String _query;
  final void Function() _changed;
  final _accounts = <String, CloudAccountView>{};
  final _open = <String, ProviderSubscription<CloudSearchState>>{};

  /// Next pages and retries waiting for a turn.
  final _waiting = <String>{};

  NotifierProvider<CloudAccountSearch, CloudSearchState> _provider(
    String uid,
  ) => cloudAccountSearchProvider((
    kind: _accounts[uid]!.kind,
    uid: uid,
    query: _query,
  ));

  /// The accounts to ask, in their order; drops the searches of the others.
  set accounts(List<CloudAccountView> accounts) {
    _accounts
      ..clear()
      ..addAll({for (final a in accounts) a.uid: a});
    _waiting.removeWhere((uid) => !_accounts.containsKey(uid));
    _open.removeWhere((uid, sub) {
      if (_accounts.containsKey(uid)) return false;
      sub.close();
      return true;
    });
  }

  List<String> get uids => [..._accounts.keys];

  String kindOf(String uid) => _accounts[uid]!.kind;

  CloudSearchState? _view(String uid) => _open[uid]?.read();

  bool _isLibrary(String uid) =>
      cloudSourceTraitsOf(_ref, _accounts[uid]!.kind)?.browseView !=
      CloudBrowseView.folder;

  /// A source of folders answers songs only; no source answers playlists here.
  bool _answers(String uid, ResultKind kind) => switch (kind) {
    ResultKind.songs => true,
    ResultKind.albums || ResultKind.artists => _isLibrary(uid),
    ResultKind.playlists => false,
  };

  static bool _loading(CloudSearchState? v) => switch (v) {
    CloudSearchLoading() => true,
    CloudSearchLibraryResults(:final loadingMoreSongs) => loadingMoreSongs,
    CloudSearchFolderResults(:final loadingMore) => loadingMore,
    CloudSearchIdle() ||
    CloudSearchOffline() ||
    CloudSearchFailure() ||
    null => false,
  };

  bool busy(String uid) =>
      !_open.containsKey(uid) || _waiting.contains(uid) || _loading(_view(uid));

  bool mayHave(String uid, ResultKind kind) => _answers(uid, kind) && busy(uid);

  /// Why the whole search of [uid] failed; null when it did not.
  OnlineFailure? failure(String uid) => switch (_view(uid)) {
    CloudSearchFailure(:final error) => _failureOf(error),
    CloudSearchOffline() => _failureOf(null),
    // Only songs are shown here: folders alone would read as "none".
    CloudSearchFolderResults(files: [], :final serverError?) => _failureOf(
      serverError,
    ),
    _ => null,
  };

  /// Why a next page of [uid] failed; null when none did.
  OnlineFailure? pageFailure(String uid) => switch (_view(uid)) {
    CloudSearchLibraryResults(:final loadMoreError, :final loadMoreOffline) ||
    CloudSearchFolderResults(:final loadMoreError, :final loadMoreOffline)
        when loadMoreError != null || loadMoreOffline =>
      _failureOf(loadMoreError),
    _ => null,
  };

  /// Only songs have next pages.
  bool pageable(String uid) =>
      !_waiting.contains(uid) &&
      pageFailure(uid) == null &&
      switch (_view(uid)) {
        CloudSearchLibraryResults(
          :final hasMoreSongs,
          :final loadingMoreSongs,
        ) =>
          hasMoreSongs && !loadingMoreSongs,
        CloudSearchFolderResults(:final hasMore, :final loadingMore) =>
          hasMore && !loadingMore,
        _ => false,
      };

  /// The load stopped at its page limit: only a scroll goes on.
  bool stalled(String uid) => switch (_view(uid)) {
    CloudSearchFolderResults(:final stalled) => stalled,
    _ => false,
  };

  /// A next page, or the failed run again, when it has a turn.
  void ask(String uid) => _waiting.add(uid);

  /// Starts what may start: first the [wanted] accounts not yet asked, then
  /// the waiting pages and retries. A run of an account no longer wanted is
  /// cancelled and frees its turn; what was answered stays.
  void pump(bool Function(String uid) wanted) {
    _waiting.removeWhere((uid) => !wanted(uid));
    _open.removeWhere((uid, sub) {
      if (wanted(uid) || !_loading(sub.read())) return false;
      sub.close();
      return true;
    });
    var running = _open.keys
        .where((uid) => _isLibrary(uid) && _loading(_view(uid)))
        .length;
    for (final uid in _accounts.keys) {
      if (_open.containsKey(uid) || !wanted(uid)) continue;
      final library = _isLibrary(uid);
      if (library && running >= everywhereMaxCloudRuns) continue;
      final sub = _open[uid] = _ref.listen(
        _provider(uid),
        (_, _) => _changed(),
      );
      // A kept answer sends no event.
      if (!_loading(sub.read())) {
        _changed();
      } else if (library) {
        running++;
      }
    }
    for (final uid in [..._waiting]) {
      final library = _isLibrary(uid);
      if (library && running >= everywhereMaxCloudRuns) continue;
      _waiting.remove(uid);
      final search = _ref.read(_provider(uid).notifier);
      unawaited(failure(uid) != null ? search.refresh() : search.loadMore());
      if (library) running++;
    }
  }

  PlaceHits hits(String uid, ResultKind kind) {
    final view = _view(uid);
    final found = <SearchHit>[
      ...switch ((view, kind)) {
        (CloudSearchLibraryResults(:final result), ResultKind.songs) => [
          for (final song in result.songs.items) CloudSongHit(uid, song),
        ],
        (CloudSearchLibraryResults(:final result), ResultKind.albums) => [
          for (final album in result.albums.items) CloudAlbumHit(uid, album),
        ],
        (CloudSearchLibraryResults(:final result), ResultKind.artists) => [
          for (final artist in result.artists.items)
            CloudArtistHit(uid, artist),
        ],
        (
          CloudSearchFolderResults(:final files, :final isLocalFilter),
          ResultKind.songs,
        ) =>
          [
            // Found on the device: neither its row, its menu nor writing it
            // may ask the server for its picture.
            for (final file in isLocalFilter ? files.map(_unlisted) : files)
              CloudSongHit(uid, file.item, file: file),
          ],
        _ => const <SearchHit>[],
      },
    ];
    // A server may send one result on two pages; a list shows it once.
    final seen = <String>{};
    return (
      hits: [
        for (final hit in found)
          if (seen.add(hit.key.id)) hit,
      ],
      pending: mayHave(uid, kind),
    );
  }

  PlaceStatus status(
    String uid,
    PlaceState settled, {
    required bool found,
    required bool pages,
  }) {
    final place = CloudPlace(uid);
    final failed = _waiting.contains(uid) ? null : failure(uid);
    if (failed != null) {
      return PlaceStatus(place, PlaceState.failed, failure: failed);
    }
    final answered = switch (_view(uid)) {
      CloudSearchLibraryResults() || CloudSearchFolderResults() => true,
      _ => false,
    };
    return PlaceStatus(
      place,
      settled,
      nothingYet: settled == PlaceState.running && !found && answered,
      pageFailure: pages ? pageFailure(uid) : null,
    );
  }
}
