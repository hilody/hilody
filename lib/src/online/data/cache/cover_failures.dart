import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'cover_fetch.dart';

/// Covers that failed lately, so a scrolled list does not hit the network
/// again for each row build. At most [max] entries, oldest dropped first.
///
/// A definite failure (refused link, bad image, 404) is kept for the run, a
/// temporary one (network, timeout, a status) for [pause]. Keyed by item and
/// link: a later card with a different, good link is not blocked. A cancel is
/// never stored.
class CoverFailureMemory {
  CoverFailureMemory({
    this.max = 512,
    this.pause = const Duration(seconds: 60),
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final int max;
  final Duration pause;
  final DateTime Function() _now;

  // Insertion-ordered: the first key is the oldest.
  final _entries = <String, _Entry>{};

  int get length => _entries.length;

  static String _key(String itemKey, String url) =>
      sha256.convert(utf8.encode('$itemKey|$url')).toString();

  /// Remembers that [failure] hit the cover of [itemKey] at [url].
  void record(
    String installId,
    String itemKey,
    String url,
    CoverFetchFailure failure,
  ) {
    if (failure == CoverFetchFailure.cancelled) return;
    final key = _key(itemKey, url);
    _entries.remove(key);
    _entries[key] = _Entry(
      installId,
      failure.definite ? null : _now().add(pause),
    );
    while (_entries.length > max) {
      _entries.remove(_entries.keys.first);
    }
  }

  /// Null when the cover may be fetched. Else a record: `retryAt` null means
  /// never again in this run.
  ({DateTime? retryAt})? blocks(String itemKey, String url) {
    final key = _key(itemKey, url);
    final entry = _entries[key];
    if (entry == null) return null;
    final until = entry.until;
    if (until == null) return (retryAt: null);
    if (!_now().isBefore(until)) {
      _entries.remove(key);
      return null;
    }
    return (retryAt: until);
  }

  /// Forgets everything recorded for [installId] (it was removed).
  void forgetInstall(String installId) =>
      _entries.removeWhere((_, e) => e.installId == installId);
}

class _Entry {
  _Entry(this.installId, this.until);

  final String installId;

  /// Null: for the run.
  final DateTime? until;
}
