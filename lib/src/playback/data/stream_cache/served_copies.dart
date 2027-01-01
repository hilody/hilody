import 'dart:async';

import 'cache_session.dart';

/// Which URLs a route just played from stored copies, so a copy the player
/// could not use is dropped once and the song loaded again.
class ServedCopies {
  static const _cap = 16;

  /// The store state of the latest URLs that had one, oldest first: a
  /// playback may be over when the player asks about it.
  final _served = <String, CacheSession>{};

  /// Dropped URLs not opened again yet: that playback is not asked about.
  final _reloading = <String>{};

  /// A new playback of [url] starts. True when it is the load that follows a
  /// [drop]: a route must not [note] it, so a reload that fails too takes the
  /// usual path.
  bool begin(String url) {
    _served.remove(url);
    return _reloading.remove(url);
  }

  void note(String url, CacheSession session) {
    _served[url] = session;
    if (_served.length > _cap) _served.remove(_served.keys.first);
  }

  /// Drops the copy of [url] when the failure of its playback is the copy's: a
  /// failed read of its file, or ([unexplained], nothing else on record) a copy
  /// an earlier playback left. [allowed] says the song may still be played.
  bool drop(
    String url, {
    required bool Function() unexplained,
    required bool Function() allowed,
  }) {
    final served = _served[url];
    if (served == null ||
        !(served.broken || (served.adopted && unexplained())) ||
        !allowed()) {
      return false;
    }
    _served.remove(url);
    _reloading.add(url);
    // Dropped first, so ending the playback completes nothing into the copy.
    unawaited(served.store.drop(served.key));
    return true;
  }
}
