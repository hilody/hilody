import 'package:logging/logging.dart';

import '../../../../database/tables.dart' show SourceKind;
import '../../../../foundation/async/cancel_token.dart';
import '../../../../foundation/result.dart';
import '../../../../storage/data/subsonic/subsonic_provider.dart';
import '../../../../storage/domain/cloud/source_error.dart';
import '../../../../storage/domain/cloud/storage_provider.dart';
import '../../../domain/cloud/cloud_lyrics.dart';
import '../playback/cloud_account_sessions.dart';

final _log = Logger('cloud.lyrics');

/// Session-scoped LRU cache of known-missing cloud lyrics lookups, keyed by
/// `(sourceUid, locator, revision)` so both Depth-1 WebDAV browse and lazy
/// lyrics fetches share "no .lrc" knowledge without extra network requests.
class CloudLyricsMissCache {
  CloudLyricsMissCache({this.maxEntries = 512});

  final int maxEntries;
  final _entries = <(String, String, String?), bool>{};

  int get length => _entries.length;

  bool hit(String sourceUid, String locator, {String? revision}) {
    final key = (sourceUid, locator, revision);
    final found = _entries.remove(key);
    if (found == null) return false;
    _entries[key] = true;
    return true;
  }

  void mark(String sourceUid, String locator, {String? revision}) {
    if (maxEntries <= 0 || sourceUid.isEmpty || locator.isEmpty) return;
    final key = (sourceUid, locator, revision);
    _entries.remove(key);
    if (_entries.length >= maxEntries) {
      _entries.remove(_entries.keys.first);
    }
    _entries[key] = true;
  }

  void clearLocator(String sourceUid, String locator) {
    if (sourceUid.isEmpty || locator.isEmpty) return;
    _entries.removeWhere((key, _) => key.$1 == sourceUid && key.$2 == locator);
  }

  void clearAccount(String sourceUid) {
    _entries.removeWhere((key, _) => key.$1 == sourceUid);
  }

  void clear() => _entries.clear();
}

/// Fetches cloud lyrics through [StorageProvider.fetchLyrics] and remembers
/// "no lyrics" answers in an in-memory per-session LRU cache.
class CloudLyricsImpl implements CloudLyrics {
  CloudLyricsImpl({
    required this.providerFor,
    required this.kindOf,
    required this.reportAuthFailed,
    this.maxMissed = 512,
    CloudLyricsMissCache? misses,
  }) : _missed = misses ?? CloudLyricsMissCache(maxEntries: maxMissed);

  factory CloudLyricsImpl.fromSessions(
    CloudAccountSessions sessions, {
    int maxMissed = 512,
    CloudLyricsMissCache? misses,
  }) {
    final impl = CloudLyricsImpl(
      providerFor: sessions.providerFor,
      kindOf: (uid) => sessions.live(uid)?.kind,
      reportAuthFailed: sessions.reportAuthFailed,
      maxMissed: maxMissed,
      misses: misses,
    );
    impl._unlisten = sessions.addDropListener(impl.clearAccount);
    return impl;
  }

  final StorageProvider? Function(String uid) providerFor;
  final String? Function(String uid) kindOf;
  final void Function(String uid) reportAuthFailed;
  final int maxMissed;

  final CloudLyricsMissCache _missed;
  final _inFlight = <String, Set<CancelToken>>{};
  void Function()? _unlisten;
  bool _disposed = false;

  int get missedCount => _missed.length;

  /// Records a known-missing lyrics sidecar (for example from a WebDAV Depth-1
  /// browse listing that found no `<stem>.lrc`) so playing the song does not
  /// send a failed request during this session.
  void markMissed(String sourceUid, String locator, {String? revision}) {
    if (_disposed) return;
    _missed.mark(sourceUid, locator, revision: revision);
  }

  /// Drops any cached "no lyrics" entries for [sourceUid] and [locator] so a
  /// later re-browse that discovers or updates the sidecar can fetch it.
  void clearMissed(String sourceUid, String locator) {
    _missed.clearLocator(sourceUid, locator);
  }

  void clearAccount(String sourceUid) {
    _missed.clearAccount(sourceUid);
    final active = _inFlight.remove(sourceUid);
    if (active != null) {
      for (final token in active.toList()) {
        token.cancel();
      }
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _unlisten?.call();
    _unlisten = null;
    _missed.clear();
    final all = _inFlight.values.expand((s) => s).toList();
    _inFlight.clear();
    for (final token in all) {
      token.cancel();
    }
  }

  @override
  Future<LyricsText?> fetch(
    String sourceUid,
    String locator, {
    String? revision,
    required CancelToken cancel,
  }) async {
    if (_disposed ||
        sourceUid.isEmpty ||
        locator.isEmpty ||
        cancel.isCancelled) {
      return null;
    }
    if (_missed.hit(sourceUid, locator, revision: revision)) return null;
    final provider = providerFor(sourceUid);
    if (provider == null) return null;
    // Capture negotiation state at lookup entry: if cooldown expires during a
    // legacy fallback, this lookup still skipped structured lyrics and must
    // not cache an empty answer for the session.
    final canRememberMiss =
        provider is! SubsonicProvider || !provider.client.extensionsPending;
    final kind = kindOf(sourceUid);
    final reqCancel = CancelToken();
    final unlink = cancel.listen(reqCancel.cancel);
    _inFlight.putIfAbsent(sourceUid, () => <CancelToken>{}).add(reqCancel);
    final Result<String?, SourceError> result;
    try {
      result = await provider.fetchLyrics(locator, cancel: reqCancel);
    } on Object catch (e) {
      _log.fine('cloud lyrics threw (${e.runtimeType})');
      return null;
    } finally {
      unlink();
      final active = _inFlight[sourceUid];
      active?.remove(reqCancel);
      if (active != null && active.isEmpty) _inFlight.remove(sourceUid);
    }
    final stale = _disposed || cancel.isCancelled || reqCancel.isCancelled;
    if (stale) return null;
    switch (result) {
      case Ok(:final value):
        if (value == null || value.trim().isEmpty) {
          if (canRememberMiss) {
            _missed.mark(sourceUid, locator, revision: revision);
          }
          return null;
        }
        return LyricsText(value, fromSidecar: kind == SourceKind.webdav);
      case Err(:final error):
        if (error.kind == SourceErrorKind.notFound) {
          if (canRememberMiss) {
            _missed.mark(sourceUid, locator, revision: revision);
          }
        } else if (error.kind == SourceErrorKind.authFailed ||
            error.kind == SourceErrorKind.authUnsupported) {
          reportAuthFailed(sourceUid);
        } else if (error.kind != SourceErrorKind.cancelled) {
          _log.fine('cloud lyrics failed (${error.kind.name})');
        }
        return null;
    }
  }
}
