import 'dart:typed_data';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../../database/state/database_providers.dart';
import '../../../../platform/state/platform_providers.dart';
import '../../../data/cloud/browse/account_browse_runner.dart';
import '../../../data/cloud/browse/browse_cover_cache.dart';
import '../../../data/cloud/browse/local_library_cover_lookup.dart';
import '../cloud_account_states_impl.dart';
import 'cloud_browse_lookup.dart';
import 'cloud_browse_services.dart';
import 'viewed_cloud_account.dart';

/// Looks up existing account-scoped library artwork bytes before falling back
/// to a remote cover request.
typedef LocalLibraryCoverLookup = Future<Uint8List?> Function(
  CloudBrowseCoverRequest request, {
  CancelToken? cancel,
});

/// Resolves an account-scoped local library `cover_key` for a browse item
/// without reading image files or issuing any network call.
typedef LocalLibraryCoverKeyLookup = Future<String?> Function(
  CloudBrowseCoverRequest request, {
  CancelToken? cancel,
});

final class _LocalCoverLookupKey {
  const _LocalCoverLookupKey({
    required this.coverRef,
    required this.localCoverKey,
    required this.albumTitle,
    required this.albumArtist,
    required this.trackLocators,
  });

  final String? coverRef;
  final String? localCoverKey;
  final String? albumTitle;
  final String? albumArtist;
  final List<String> trackLocators;

  @override
  bool operator ==(Object other) =>
      other is _LocalCoverLookupKey &&
      other.coverRef == coverRef &&
      other.localCoverKey == localCoverKey &&
      other.albumTitle == albumTitle &&
      other.albumArtist == albumArtist &&
      listEquals(other.trackLocators, trackLocators);

  @override
  int get hashCode => Object.hash(
    coverRef,
    localCoverKey,
    albumTitle,
    albumArtist,
    Object.hashAll(trackLocators),
  );
}

/// Family argument for [cloudBrowseCoverProvider].
///
/// Snapshots [trackLocators] at construction so later mutations to the
/// caller's list cannot alter provider identity or lookup inputs.
final class CloudBrowseCoverRequest {
  CloudBrowseCoverRequest({
    required this.kind,
    required this.uid,
    required this.cardPx,
    this.coverRef,
    this.localCoverKey,
    this.albumTitle,
    this.albumArtist,
    this.fileLocator,
    Iterable<String> trackLocators = const [],
  }) : trackLocators = List<String>.unmodifiable(trackLocators);

  final String kind;
  final String uid;
  final double cardPx;
  final String? coverRef;

  /// Optional library `cover_key` verified against [uid]'s live source before
  /// reading cached local files.
  final String? localCoverKey;

  /// Optional album title and artist pair for account-scoped lookup of a known
  /// library track cover before calling the server (both must be non-empty).
  final String? albumTitle;
  final String? albumArtist;

  /// A file whose source answers its picture by locator
  /// (`CloudSongItem.listedCover`), asked when no local artwork is found.
  final String? fileLocator;

  /// Immutable snapshot of optional track locators on [uid] (e.g. from an
  /// album detail) checked for locally imported artwork before calling the
  /// server.
  final List<String> trackLocators;

  /// Equality key over every input consulted by [LocalLibraryCoverReader].
  Object get localLookupKey => _LocalCoverLookupKey(
    coverRef: coverRef,
    localCoverKey: localCoverKey,
    albumTitle: albumTitle,
    albumArtist: albumArtist,
    trackLocators: trackLocators,
  );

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
      other.fileLocator == fileLocator &&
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
    fileLocator,
    Object.hashAll(trackLocators),
  );
}

/// Account-scoped lookup of local library artwork for a browse thumbnail
/// request before falling back to remote cover fetches.
final localLibraryCoverLookupProvider = Provider<LocalLibraryCoverLookup>((
  ref,
) {
  var disposed = false;
  ref.onDispose(() => disposed = true);
  return (request, {CancelToken? cancel}) {
    if (disposed || (cancel?.isCancelled ?? false)) {
      return Future<Uint8List?>.value(null);
    }
    final reader = LocalLibraryCoverReader(
      ref.read(appDatabaseProvider),
      ref.read(appPathsProvider).cacheDir.path,
    );
    return reader.read(
      uid: request.uid,
      cardPx: request.cardPx,
      coverRef: request.coverRef,
      localCoverKey: request.localCoverKey,
      albumTitle: request.albumTitle,
      albumArtist: request.albumArtist,
      trackLocators: request.trackLocators,
      isCancelled: () => disposed || (cancel?.isCancelled ?? false),
    );
  };
});

/// Account-scoped lookup of a local library `cover_key` reusing
/// [LocalLibraryCoverReader.resolveCoverKey].
final localLibraryCoverKeyLookupProvider = Provider<LocalLibraryCoverKeyLookup>(
  (ref) {
    var disposed = false;
    ref.onDispose(() => disposed = true);
    return (request, {CancelToken? cancel}) {
      if (disposed || (cancel?.isCancelled ?? false)) {
        return Future<String?>.value(null);
      }
      final reader = LocalLibraryCoverReader(ref.read(appDatabaseProvider), '');
      return reader.resolveCoverKey(
        uid: request.uid,
        coverRef: request.coverRef,
        localCoverKey: request.localCoverKey,
        albumTitle: request.albumTitle,
        albumArtist: request.albumArtist,
        trackLocators: request.trackLocators,
        isCancelled: () => disposed || (cancel?.isCancelled ?? false),
      );
    };
  },
);

/// Auto-disposed one-shot local `cover_key` lookup for a browsed cloud item.
/// Never watches the `tracks` table.
final cloudLocalCoverKeyProvider = FutureProvider.autoDispose
    .family<String?, CloudBrowseCoverRequest>((ref, arg) {
      final cancel = CancelToken();
      ref.onDispose(cancel.cancel);
      return ref.watch(localLibraryCoverKeyLookupProvider)(arg, cancel: cancel);
    });

/// Session-scoped LRU cache for interactive browse cover thumbnails.
final browseCoverCacheProvider = Provider<BrowseCoverCache>((ref) {
  final cache = BrowseCoverCache();
  retainBrowseAccounts(ref, cache.retainAccounts);
  ref.onDispose(cache.clear);
  return cache;
});

/// The thumbnail of [arg] fetched on [runner]. Checks the in-memory cache
/// first, consults account-scoped local library artwork (allowing unseen
/// explicit keys to check local artwork even after a remote no-cover marker,
/// and keeping local-only lookups retryable when `coverRef` is blank), and
/// runs remote fetches (including lookup) through [runner].
Future<Uint8List?> _browseCover(
  Ref ref,
  CloudBrowseCoverRequest arg,
  AccountBrowseRunner runner,
) {
  final cache = ref.watch(browseCoverCacheProvider);
  final lookup = ref.watch(cloudBrowseLookupProvider);
  final localArtwork = ref.watch(localLibraryCoverLookupProvider);
  final fileCover = ref.watch(cloudFileCoverProvider);
  final file = arg.fileLocator;
  final cancel = CancelToken();
  ref.onDispose(cancel.cancel);
  return cache.fetchWithRunner(
    uid: arg.uid,
    coverRef: file ?? arg.coverRef,
    fetchFile: file == null ? null : (token) => fileCover(arg.uid, file, token),
    cardPx: arg.cardPx,
    runner: runner,
    browseFor: (uid, token) =>
        lendBrowseAdapter<LibraryCloudBrowse>(lookup, uid, token),
    loadLocal: () => localArtwork(arg, cancel: cancel),
    localMissKey: arg.localLookupKey,
    cancel: cancel,
  );
}

/// Auto-disposed cover thumbnail provider scoped to the viewed account of
/// `arg.kind`, through [accountBrowseRunnerProvider].
final cloudBrowseCoverProvider = FutureProvider.autoDispose
    .family<Uint8List?, CloudBrowseCoverRequest>((ref, arg) async {
      final viewedUid = ref.watch(viewedCloudAccountUidProvider(arg.kind));
      if (viewedUid == null || viewedUid != arg.uid) return null;
      return _browseCover(
        ref,
        arg,
        ref.watch(accountBrowseRunnerProvider(arg.kind)),
      );
    });

/// The thumbnail of any live account, viewed or not: for the rows of a search
/// of every place. Shares [browseCoverCacheProvider] with the Cloud page.
final cloudAccountCoverProvider = FutureProvider.autoDispose
    .family<Uint8List?, CloudBrowseCoverRequest>((ref, arg) async {
      final live = ref.watch(
        cloudAccountsProvider.select(
          (accounts) => accounts.value?.any((a) => a.uid == arg.uid) ?? false,
        ),
      );
      if (!live) return null;
      return _browseCover(
        ref,
        arg,
        ref.watch(cloudAccountRunnerProvider(arg.uid)),
      );
    });
