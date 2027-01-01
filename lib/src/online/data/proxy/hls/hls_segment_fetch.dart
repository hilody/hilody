import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import '../../../../playback/domain/remote_playback.dart';
import '../../../../plugins/data/net/plugin_http.dart';
import '../../../../foundation/async/cancel_token.dart';
import '../../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../../playback/data/stream_proxy/proxy_refusal.dart';
import '../upstream_judge.dart';
import 'flat_refusal.dart';
import 'fmp4_segment_check.dart';
import 'hls_aes.dart';
import 'hls_failure.dart';
import 'hls_fetch.dart';
import 'hls_key_store.dart';
import 'hls_open.dart' show HlsFlat;

final _log = Logger('online.proxy');

/// What one segment demand found.
sealed class SegmentRead {
  const SegmentRead();
}

/// A checked, stripped segment: what goes first in its slot.
final class SegmentOk extends SegmentRead {
  const SegmentOk(this.bytes, {this.cuts = 0});

  final Uint8List bytes;

  /// [Playthrough.cuts] when the request that fetched it began (see
  /// [BodyStream.reached]).
  final int cuts;

  @override
  String toString() => 'SegmentOk(${bytes.length} bytes)';
}

/// The segment is not coming. [gen] is the answer generation of the links the
/// fetch used, so the recovery can tell a refusal of an older answer from one
/// of the current answer. A cancelled cut (the body left, the playthrough
/// ended) has no failure: nothing is recorded for it.
final class SegmentCut extends SegmentRead {
  const SegmentCut(RemoteFailure this.failure, {required this.gen});

  const SegmentCut.cancelled() : failure = null, gen = 0;

  final RemoteFailure? failure;
  final int gen;
}

/// Fetches one segment of the stream: [Future] of [SegmentRead].
typedef SegmentFetch = Future<SegmentRead> Function(
  int k, {
  required CancelToken cancel,
  bool Function()? takeRequest,
});

/// What one fetch works from, read once when it starts: the links and layout
/// of the current answer, that answer's generation, and the hosts the install
/// allows now (null: the install is gone).
typedef FetchSnapshot = ({HlsFlat flat, int gen, UpstreamSite? site});

/// Runs a segment decryptor; exists for tests to hold a decrypt.
typedef DecryptRunner = Future<Uint8List> Function(
  SegmentDecryptor decrypt,
  Uint8List key,
  Uint8List iv,
  Uint8List data,
);

/// Whole segment, then check, strip and the length guard. One try per call:
/// the body's recovery decides about retries.
///
/// One per playthrough: it remembers the stripped length of every segment it
/// served (`0` = unknown), so a refetch of another length (the origin
/// re-encoded it) is refused instead of shifting the `free` header of the
/// slot. That memory survives a swap of the links.
class SegmentFetcher {
  SegmentFetcher({
    required this.current,
    required this.refusal,
    required this.client,
    required this.limits,
    required this.clock,
    this.decrypt = decryptAes128Cbc,
    this.onNoStore,
    DecryptRunner? runDecrypt,
  }) : runDecrypt = runDecrypt ?? _decryptOffThread;

  /// Read once, synchronously, at the start of a fetch: a swap in the middle
  /// of it changes nothing for that fetch, so links, cookies, hosts and
  /// generation always belong together.
  final FetchSnapshot Function() current;

  /// A failure the fetcher itself makes (it needs no install view).
  final RemoteFailure Function(ProxyRefusal) refusal;
  final PluginHttpClient client;
  final ProxyLimits limits;
  final OpenClock clock;
  final SegmentDecryptor decrypt;

  /// Called for a segment answer that may not be stored, before its bytes are
  /// handed out.
  final void Function()? onNoStore;

  /// Runs [decrypt] for one segment; exists for tests to hold a decrypt.
  final DecryptRunner runDecrypt;

  late final Int32List _served = Int32List(current().flat.layout.segmentCount);
  late final HlsKeyStore _keys = HlsKeyStore(
    client: client,
    limits: limits,
    clock: clock,
  );

  /// What a fetch that threw becomes: a segment that cannot be served.
  SegmentCut thrown() =>
      SegmentCut(refusal(ProxyRefusal.badAnswer), gen: current().gen);

  /// Segment [k]. The fetch asks [takeRequest] before every upstream request
  /// and stops when [cancel] fires. Nothing is thrown.
  Future<SegmentRead> fetch(
    int k, {
    required CancelToken cancel,
    bool Function()? takeRequest,
  }) async {
    final snap = current();
    final flat = snap.flat;
    final layout = flat.layout;
    if (k < 0 || k >= layout.segmentCount) return const SegmentCut.cancelled();
    final site = snap.site;
    if (site == null) {
      return SegmentCut(refusal(ProxyRefusal.sourceRemoved), gen: snap.gen);
    }
    final key = flat.key;
    final cap = math.min(layout.slotSizeOf(k) - 8, limits.maxSegmentBytes);
    final fetchCap = key == null ? cap : cap + 16;
    final got = await fetchWhole(
      flat.segmentUris[k],
      flat.origin.headers,
      headerOrigin: flat.headerOrigin,
      site: site,
      client: client,
      limits: limits,
      cap: fetchCap,
      deadline: limits.demandBudget,
      headDeadline: limits.chunkHeadDeadline,
      cancel: cancel,
      takeRequest: takeRequest,
      onNoStore: onNoStore,
    );
    if (cancel.isCancelled) return const SegmentCut.cancelled();
    switch (got) {
      case WholeOk(:final bytes):
        if (key == null) return _checked(snap, site, k, bytes, cap);
        final keyRead = await _keys.get(
          key.uri,
          headers: flat.origin.headers,
          headerOrigin: flat.headerOrigin,
          site: site,
          cancel: cancel,
          takeRequest: takeRequest,
        );
        if (cancel.isCancelled) return const SegmentCut.cancelled();
        final Uint8List keyBytes;
        switch (keyRead) {
          case KeyCancelled():
            return const SegmentCut.cancelled();
          case KeyFailed(:final failure):
            return SegmentCut(failure, gen: snap.gen);
          case KeyOk(:final bytes):
            keyBytes = bytes;
        }
        final Uint8List plain;
        try {
          final iv = key.iv ?? hlsIv(flat.mediaSequence + k);
          plain = await runDecrypt(decrypt, keyBytes, iv, bytes);
        } on FlatRefusal catch (e) {
          if (cancel.isCancelled) return const SegmentCut.cancelled();
          _keys.forget(key.uri, keyBytes);
          _log.info(
            'hls segment decrypt refused ${e.kind.name} (${site.installId})',
          );
          return SegmentCut(refusal(ProxyRefusal.badAnswer), gen: snap.gen);
        } on Object catch (e) {
          if (cancel.isCancelled) return const SegmentCut.cancelled();
          _keys.forget(key.uri, keyBytes);
          _log.warning('hls segment decrypt failed (${e.runtimeType})');
          return SegmentCut(refusal(ProxyRefusal.badAnswer), gen: snap.gen);
        }
        if (cancel.isCancelled) return const SegmentCut.cancelled();
        final checked = _checked(snap, site, k, plain, cap);
        if (checked is! SegmentOk) {
          _keys.forget(key.uri, keyBytes);
        }
        return checked;
      case WholeTooLarge():
        _log.info('hls segment too large (${site.installId})');
        return SegmentCut(refusal(ProxyRefusal.badAnswer), gen: snap.gen);
      default:
        final failure = failureOfWhole(got, 'segment', site, clock.now);
        return failure == null
            ? const SegmentCut.cancelled()
            : SegmentCut(failure, gen: snap.gen);
    }
  }

  SegmentRead _checked(
    FetchSnapshot snap,
    UpstreamSite site,
    int k,
    Uint8List bytes,
    int cap,
  ) {
    final layout = snap.flat.layout;
    SegmentCut bad([ProxyRefusal why = ProxyRefusal.badAnswer]) =>
        SegmentCut(refusal(why), gen: snap.gen);
    final CheckedSegment checked;
    try {
      checked = checkSegment(
        bytes,
        maxBytes: cap,
        expectedTfdt: layout.expectedTfdt(k),
        timescale: layout.facts.timescale,
        extinfUs: layout.durationUs(k),
        trackId: layout.facts.trackId,
      );
    } on FlatRefusal catch (e) {
      _log.info('hls segment refused ${e.kind.name} (${site.installId})');
      return bad();
    } on Object catch (e) {
      // The bytes are untrusted: a malformed box must refuse, not crash.
      _log.warning('hls segment check failed (${e.runtimeType})');
      return bad();
    }
    final length = checked.bytes.length;
    if (_served[k] != 0 && _served[k] != length) {
      _log.info('hls segment changed length (${site.installId})');
      // After a refresh another length means another file: retire the stream.
      return bad(
        snap.gen > 1 ? ProxyRefusal.sizeChanged : ProxyRefusal.badAnswer,
      );
    }
    _served[k] = length;
    if (checked.driftMs > 100) {
      _log.info('hls segment drift ${checked.driftMs} ms (${site.installId})');
    }
    return SegmentOk(checked.bytes);
  }
}

/// Runs [decrypt] on a short-lived isolate without capturing [SegmentFetcher].
Future<Uint8List> _decryptOffThread(
  SegmentDecryptor decrypt,
  Uint8List key,
  Uint8List iv,
  Uint8List bytes,
) => Isolate.run(() => decrypt(key, iv, bytes));
