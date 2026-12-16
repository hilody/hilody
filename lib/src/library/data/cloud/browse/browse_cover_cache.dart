import 'dart:async';
import 'dart:typed_data';

import '../../../../foundation/async/cancel_token.dart';
import '../../../../foundation/result.dart';
import '../../../../platform/domain/network_cost.dart';
import '../../../../storage/domain/cloud/browse/library_cloud_browse.dart';
import '../../../../storage/domain/cloud/source_error.dart';
import '../../../domain/cloud/browse/browse_result.dart';
import 'account_browse_runner.dart';

/// Rounds 2x the display card pixel size up to 300 or 600 for thumbnail fetches.
int browseCoverSize(num cardPx) => cardPx * 2 <= 300 ? 300 : 600;

/// Session-scoped in-memory LRU cache of browse thumbnail images.
///
/// Interactive cover fetches are not blocked by metered-data settings; only an
/// offline connection skips the request.
final class BrowseCoverCache {
  BrowseCoverCache({this.capacity = defaultCapacity, this._networkCost}) {
    if (capacity < 1) {
      throw ArgumentError.value(capacity, 'capacity', 'must be >= 1');
    }
  }

  static const int defaultCapacity = 200;

  final int capacity;
  final NetworkCostLevel Function()? _networkCost;
  final _images = <(String, String, int), Uint8List>{};
  final _noCover = <(String, String)>{};

  /// Number of cached thumbnail images currently held in memory.
  int get length => _images.length;

  /// True when `(uid, coverRef)` is remembered as having no cover in this
  /// session.
  bool hasNoCover(String uid, String coverRef) =>
      _noCover.contains((uid, coverRef));

  /// Returns cached image bytes for `(uid, coverRef, size)` without issuing a
  /// request, promoting a hit to most-recently-used.
  Uint8List? get(String uid, String coverRef, int size) {
    final key = (uid, coverRef, size);
    final cached = _images.remove(key);
    if (cached != null) {
      _images[key] = cached;
    }
    return cached;
  }

  /// Stores [bytes] for `(uid, coverRef, size)`, evicting the least-recently-
  /// used image when over [capacity].
  void put(String uid, String coverRef, int size, Uint8List bytes) {
    final key = (uid, coverRef, size);
    _images.remove(key);
    _images[key] = bytes;
    while (_images.length > capacity) {
      _images.remove(_images.keys.first);
    }
  }

  /// Remembers `(uid, coverRef)` as having no cover for the rest of the
  /// session.
  void markNoCover(String uid, String coverRef) {
    _noCover.add((uid, coverRef));
  }

  /// Returns cached cover bytes or fetches them at [browseCoverSize(cardPx)].
  ///
  /// Returns null without making a request when [coverRef] is null/blank, when
  /// `(uid, coverRef)` is already known to have no cover in this session, or
  /// when the device is offline. Non-image responses (null, empty, or starting
  /// with `<` or `{`) are remembered as having no cover for the session unless
  /// cancelled before the write. Transient [Err] responses are not marked as
  /// no-cover so later attempts can retry.
  Future<Uint8List?> fetch({
    required String uid,
    required String? coverRef,
    required num cardPx,
    required LibraryCloudBrowse browse,
    required CancelToken cancel,
    bool Function()? isValid,
  }) async {
    if (coverRef == null || coverRef.trim().isEmpty) return null;
    if (hasNoCover(uid, coverRef)) return null;

    final size = browseCoverSize(cardPx);
    final cached = get(uid, coverRef, size);
    if (cached != null) return cached;

    if (_networkCost?.call() == NetworkCostLevel.offline) return null;
    if (cancel.isCancelled || (isValid != null && !isValid())) return null;

    final result = await browse.cover(coverRef, size: size, cancel: cancel);
    if (cancel.isCancelled || (isValid != null && !isValid())) return null;
    switch (result) {
      case Err():
        return null;
      case Ok(:final value):
        return _commitResult(uid, coverRef, size, value);
    }
  }

  /// Resolves a browse thumbnail for [uid] through [runner], checking optional
  /// account-scoped local library artwork before any remote fallback.
  ///
  /// Rejects accounts that are not the active viewed account on [runner],
  /// enforces `needsLogin` / 401 reporting / 10-second deadline / offline via
  /// [runner], checks cancellation and account generation before any cache
  /// mutation, and keeps transient errors retryable.
  Future<Uint8List?> fetchWithRunner({
    required String uid,
    required String? coverRef,
    required num cardPx,
    required AccountBrowseRunner runner,
    required FutureOr<LibraryCloudBrowse?> Function(String uid) browseFor,
    required CancelToken cancel,
    FutureOr<Uint8List?> Function()? loadLocal,
  }) async {
    if (cancel.isCancelled) return null;
    final gen = runner.activeGenerationFor(uid);
    if (gen == null) return null;
    if (runner.isNeedsLogin(uid)) return null;

    if (loadLocal != null) {
      try {
        final localBytes = await loadLocal();
        if (cancel.isCancelled || !runner.isActive(uid, gen)) return null;
        if (localBytes != null && localBytes.isNotEmpty) {
          return localBytes;
        }
      } catch (_) {
        if (cancel.isCancelled || !runner.isActive(uid, gen)) return null;
      }
    }

    if (coverRef == null || coverRef.trim().isEmpty) return null;
    if (hasNoCover(uid, coverRef)) return null;

    final size = browseCoverSize(cardPx);
    final cached = get(uid, coverRef, size);
    if (cached != null) return cached;

    final BrowseResult<Uint8List?> result;
    try {
      result = await runner.run<Uint8List?>(
        uid,
        (token) async {
          final browse = await browseFor(uid);
          if (token.isCancelled || !runner.isActive(uid, gen)) {
            return const Err(SourceError(SourceErrorKind.cancelled));
          }
          if (browse == null) {
            return const Err(SourceError(SourceErrorKind.notThisProtocol));
          }
          return browse.cover(coverRef, size: size, cancel: token);
        },
        cancel: cancel,
        expectedGeneration: gen,
      );
    } catch (_) {
      return null;
    }

    if (cancel.isCancelled || !runner.isActive(uid, gen)) return null;

    switch (result) {
      case BrowseItems(:final value):
        return _commitResult(uid, coverRef, size, value);
      case BrowseOffline<Uint8List?>() || BrowseFailure<Uint8List?>():
        return null;
    }
  }

  Uint8List? _commitResult(
    String uid,
    String coverRef,
    int size,
    Uint8List? value,
  ) {
    if (value == null || value.isEmpty || _looksNonImage(value)) {
      markNoCover(uid, coverRef);
      return null;
    }
    put(uid, coverRef, size, value);
    return value;
  }

  /// Drops cached images and no-cover markers for [uid].
  void invalidateAccount(String uid) {
    _images.removeWhere((key, _) => key.$1 == uid);
    _noCover.removeWhere((key) => key.$1 == uid);
  }

  /// Drops cached images and no-cover markers for accounts not in [liveUids].
  void retainAccounts(Set<String> liveUids) {
    _images.removeWhere((key, _) => !liveUids.contains(key.$1));
    _noCover.removeWhere((key) => !liveUids.contains(key.$1));
  }

  /// Clears all cached images and no-cover markers.
  void clear() {
    _images.clear();
    _noCover.clear();
  }
}

bool _looksNonImage(Uint8List bytes) {
  for (final byte in bytes) {
    if (byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D) {
      continue;
    }
    // `<` (XML/HTML) or `{` (JSON)
    return byte == 0x3C || byte == 0x7B;
  }
  return true;
}
