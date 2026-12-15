import 'dart:typed_data';

import '../../../../foundation/async/cancel_token.dart';
import '../../../../foundation/result.dart';
import '../../../../platform/domain/network_cost.dart';
import '../../../../storage/domain/cloud/browse/library_cloud_browse.dart';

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

  /// Returns cached cover bytes or fetches them at [browseCoverSize(cardPx)].
  ///
  /// Returns null without making a request when [coverRef] is null/blank, when
  /// `(uid, coverRef)` is already known to have no cover in this session, or
  /// when the device is offline. Non-image responses (null, empty, or starting
  /// with `<` or `{`) are remembered as having no cover for the session.
  Future<Uint8List?> fetch({
    required String uid,
    required String? coverRef,
    required num cardPx,
    required LibraryCloudBrowse browse,
    required CancelToken cancel,
  }) async {
    if (coverRef == null || coverRef.trim().isEmpty) return null;
    if (_noCover.contains((uid, coverRef))) return null;

    final size = browseCoverSize(cardPx);
    final key = (uid, coverRef, size);
    final cached = _images.remove(key);
    if (cached != null) {
      _images[key] = cached;
      return cached;
    }

    if (_networkCost?.call() == NetworkCostLevel.offline) return null;
    if (cancel.isCancelled) return null;

    final result = await browse.cover(coverRef, size: size, cancel: cancel);
    switch (result) {
      case Err():
        return null;
      case Ok(:final value):
        if (value == null || value.isEmpty || _looksNonImage(value)) {
          _noCover.add((uid, coverRef));
          return null;
        }
        _images.remove(key);
        _images[key] = value;
        while (_images.length > capacity) {
          _images.remove(_images.keys.first);
        }
        return value;
    }
  }

  /// Drops cached images and no-cover markers for [uid].
  void invalidateAccount(String uid) {
    _images.removeWhere((key, _) => key.$1 == uid);
    _noCover.removeWhere((key) => key.$1 == uid);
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
