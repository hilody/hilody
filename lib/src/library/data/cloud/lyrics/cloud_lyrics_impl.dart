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

/// Fetches cloud lyrics through [StorageProvider.fetchLyrics] and remembers
/// "no lyrics" answers in an in-memory per-session LRU cache.
class CloudLyricsImpl implements CloudLyrics {
  CloudLyricsImpl({
    required this.providerFor,
    required this.kindOf,
    required this.reportAuthFailed,
    this.maxMissed = 512,
  });

  factory CloudLyricsImpl.fromSessions(
    CloudAccountSessions sessions, {
    int maxMissed = 512,
  }) {
    final impl = CloudLyricsImpl(
      providerFor: sessions.providerFor,
      kindOf: (uid) => sessions.live(uid)?.kind,
      reportAuthFailed: sessions.reportAuthFailed,
      maxMissed: maxMissed,
    );
    impl._unlisten = sessions.addDropListener(impl.clearAccount);
    return impl;
  }

  final StorageProvider? Function(String uid) providerFor;
  final String? Function(String uid) kindOf;
  final void Function(String uid) reportAuthFailed;
  final int maxMissed;

  final _missed = <(String, String, String?), bool>{};
  final _inFlight = <String, Set<CancelToken>>{};
  void Function()? _unlisten;
  bool _disposed = false;

  int get missedCount => _missed.length;

  void clearAccount(String sourceUid) {
    _missed.removeWhere((key, _) => key.$1 == sourceUid);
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

  bool _isMissed((String, String, String?) key) {
    final hit = _missed.remove(key);
    if (hit == null) return false;
    _missed[key] = true;
    return true;
  }

  void _rememberMiss((String, String, String?) key) {
    if (maxMissed <= 0) return;
    _missed.remove(key);
    if (_missed.length >= maxMissed) {
      _missed.remove(_missed.keys.first);
    }
    _missed[key] = true;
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
    final key = (sourceUid, locator, revision);
    if (_isMissed(key)) return null;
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
          if (canRememberMiss) _rememberMiss(key);
          return null;
        }
        return LyricsText(value, fromSidecar: kind == SourceKind.webdav);
      case Err(:final error):
        if (error.kind == SourceErrorKind.notFound) {
          if (canRememberMiss) _rememberMiss(key);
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
