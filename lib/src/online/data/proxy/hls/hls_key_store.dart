import 'dart:async';
import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../../../../foundation/async/cancel_token.dart';
import '../../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import '../../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../../playback/data/stream_proxy/proxy_refusal.dart';
import '../../../../playback/domain/remote_playback.dart';
import '../../../../plugins/data/net/plugin_http.dart';
import '../upstream_judge.dart';
import 'hls_failure.dart';
import 'hls_fetch.dart';

final _log = Logger('online.proxy');

/// Exact size of an AES-128 key.
const _keyBytes = 16;

/// Fetch cap for a key resource (larger than [_keyBytes] so oversized bodies
/// are recognized cleanly as bad answers).
const _keyCapBytes = 64;

/// Result of demanding one HLS AES-128 key.
sealed class KeyRead {
  const KeyRead();
}

/// The 16-byte AES-128 key. [toString] never prints key bytes.
final class KeyOk extends KeyRead {
  const KeyOk(this.bytes);

  final Uint8List bytes;

  @override
  String toString() => 'KeyOk(${bytes.length} bytes)';
}

/// The key fetch failed with a recordable failure.
final class KeyFailed extends KeyRead {
  const KeyFailed(this.failure);

  final RemoteFailure failure;
}

/// The key demand was cancelled before a result arrived.
final class KeyCancelled extends KeyRead {
  const KeyCancelled();
}

/// Per-playthrough single-flight store of HLS AES-128 keys, keyed by URI.
///
/// Successful 16-byte keys are kept for the playthrough; failures and cancels
/// are never cached so a subsequent demand retries. Never logs key bytes or
/// key URIs.
class HlsKeyStore {
  HlsKeyStore({
    required this.client,
    required this.limits,
    required this.clock,
  });

  final PluginHttpClient client;
  final ProxyLimits limits;
  final OpenClock clock;

  final _keys = <Uri, Uint8List>{};
  final _inFlight = <Uri, Future<KeyRead>>{};

  /// Returns the 16-byte key at [uri], fetching it once per URI with
  /// single-flight deduplication across concurrent demands.
  Future<KeyRead> get(
    Uri uri, {
    required Map<String, String> headers,
    required String headerOrigin,
    required UpstreamSite site,
    required CancelToken cancel,
    bool Function()? takeRequest,
  }) async {
    while (true) {
      if (cancel.isCancelled) return const KeyCancelled();
      final cached = _keys[uri];
      if (cached != null) return KeyOk(cached);
      var flight = _inFlight[uri];
      if (flight == null) {
        flight = _fetch(
          uri,
          headers: headers,
          headerOrigin: headerOrigin,
          site: site,
          cancel: cancel,
          takeRequest: takeRequest,
        );
        _inFlight[uri] = flight;
      }
      final outcome = await _awaitOrCancel(flight, cancel);
      if (cancel.isCancelled) return const KeyCancelled();
      if (outcome is KeyCancelled) continue;
      return outcome;
    }
  }

  /// Drops the cached key for [uri] only if it is still the exact [stale]
  /// instance, so a late failure on an older key cannot evict a newer key
  /// cached in the meantime.
  void forget(Uri uri, Uint8List stale) {
    if (identical(_keys[uri], stale)) {
      _keys.remove(uri);
    }
  }

  Future<KeyRead> _fetch(
    Uri uri, {
    required Map<String, String> headers,
    required String headerOrigin,
    required UpstreamSite site,
    required CancelToken cancel,
    bool Function()? takeRequest,
  }) async {
    try {
      final got = await fetchWhole(
        uri,
        headers,
        headerOrigin: headerOrigin,
        site: site,
        client: client,
        limits: limits,
        cap: _keyCapBytes,
        deadline: limits.demandBudget,
        headDeadline: limits.chunkHeadDeadline,
        cancel: cancel,
        takeRequest: takeRequest,
      );
      if (cancel.isCancelled) return const KeyCancelled();
      switch (got) {
        case WholeOk(:final bytes):
          if (bytes.length != _keyBytes) {
            _log.info('hls bad-key (${site.installId})');
            return KeyFailed(
              failureOfRefusal(
                ProxyRefusal.badAnswer,
                installId: site.installId,
                sourceName: site.sourceName,
              ),
            );
          }
          _keys[uri] = bytes;
          return KeyOk(bytes);
        case WholeTooLarge():
          _log.info('hls bad-key (${site.installId})');
          return KeyFailed(
            failureOfRefusal(
              ProxyRefusal.badAnswer,
              installId: site.installId,
              sourceName: site.sourceName,
            ),
          );
        default:
          final failure = failureOfWhole(got, 'key', site, clock.now);
          return failure == null ? const KeyCancelled() : KeyFailed(failure);
      }
    } finally {
      _inFlight.remove(uri);
    }
  }

  static Future<KeyRead> _awaitOrCancel(
    Future<KeyRead> flight,
    CancelToken cancel,
  ) {
    if (cancel.isCancelled) return Future.value(const KeyCancelled());
    final done = Completer<KeyRead>();
    final off = cancel.listen(() {
      if (!done.isCompleted) done.complete(const KeyCancelled());
    });
    flight.then(
      (value) {
        off();
        if (!done.isCompleted) done.complete(value);
      },
      onError: (Object e, StackTrace s) {
        off();
        if (!done.isCompleted) done.completeError(e, s);
      },
    );
    return done.future;
  }

  /// Never prints key bytes or key URIs.
  @override
  String toString() => 'HlsKeyStore(${_keys.length} keys)';
}
