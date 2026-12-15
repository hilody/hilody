import 'dart:typed_data';

import '../../../foundation/result.dart';
import '../../../playback/domain/remote_playback.dart';
import '../../../plugins/data/net/plugin_http.dart';
import '../../../foundation/async/cancel_token.dart';
import '../proxy/hls/hls_fetch.dart';
import '../../../playback/data/stream_proxy/proxy_limits.dart';
import '../../../playback/data/stream_proxy/proxy_refusal.dart';
import '../proxy/upstream_judge.dart';

/// Biggest cover download. Larger bodies are refused before they are read on.
const int coverMaxBytes = 2 * 1024 * 1024;

/// Whole fetch (connect, redirects, body) must end within this.
const Duration coverFetchDeadline = Duration(seconds: 15);

/// Why a cover could not be fetched.
enum CoverFetchFailure {
  /// The link or a redirect hop is not allowed for this install.
  refused(definite: true),

  /// The name resolved to a private or reserved address.
  blockedAddress(definite: true),
  tooLarge(definite: true),

  /// The bytes are not a PNG, JPEG or WebP, or cannot be decoded.
  badImage(definite: true),

  /// 404 or 410.
  gone(definite: true),

  /// Any other status, 429 included.
  httpStatus(definite: false),
  network(definite: false),
  timeout(definite: false),

  /// The caller cancelled: nothing is remembered.
  cancelled(definite: false);

  const CoverFetchFailure({required this.definite});

  /// Kept for the whole run; the others are tried again after a pause.
  final bool definite;
}

/// Downloads the cover at [url] for the install [site]: the proxy's whole-body
/// fetch ([url] on a declared and consented host, redirects to any public
/// host, one deadline, [coverMaxBytes]), then a cheap check of the image
/// signature. Decoding is the importer's job. Never throws.
Future<Result<Uint8List, CoverFetchFailure>> fetchCover(
  String url, {
  required UpstreamSite site,
  required PluginHttpClient client,
  required CancelToken cancel,
  ProxyLimits limits = const ProxyLimits(),
  Duration deadline = coverFetchDeadline,
  int cap = coverMaxBytes,
}) async {
  // The raw text is judged (a spelled `:443` is refused, Uri would drop it).
  final uri = judgeUpstreamUrl(url, site);
  if (uri == null) return const Err(CoverFetchFailure.refused);
  final WholeResult whole;
  try {
    whole = await fetchWhole(
      uri,
      const {},
      originHost: uri.host,
      site: site,
      client: client,
      limits: limits,
      cap: cap,
      deadline: deadline,
      cancel: cancel,
    );
  } on Object {
    // fetchWhole reports failures as values; this only guards a bug in it.
    return Err(
      cancel.isCancelled
          ? CoverFetchFailure.cancelled
          : CoverFetchFailure.network,
    );
  }
  switch (whole) {
    case WholeOk(:final bytes):
      return looksLikeImage(bytes)
          ? Ok(bytes)
          : const Err(CoverFetchFailure.badImage);
    case WholeTooLarge():
      return const Err(CoverFetchFailure.tooLarge);
    case WholeStatus(:final status):
      return Err(
        status == 404 || status == 410
            ? CoverFetchFailure.gone
            : CoverFetchFailure.httpStatus,
      );
    case WholeFailed(:final failure):
      return Err(_failureOf(failure, cancel));
  }
}

CoverFetchFailure _failureOf(RemoteFailure? failure, CancelToken cancel) {
  if (failure == null) return CoverFetchFailure.cancelled;
  if (cancel.isCancelled) return CoverFetchFailure.cancelled;
  switch (failure.code) {
    case codeBlockedHost || codeRedirectBlocked:
      return CoverFetchFailure.refused;
    case codeBlockedAddress || codeRedirectAddress:
      return CoverFetchFailure.blockedAddress;
    case codeTimeout || codeStall:
      return CoverFetchFailure.timeout;
  }
  if (failure.kind == RemoteFailureKind.busy) return CoverFetchFailure.timeout;
  // Offline, a body cut short, an answer the fetch cannot use: a later try
  // may work, so none of it is held against the link for the whole run.
  return CoverFetchFailure.network;
}

/// True when [b] starts like a JPEG, PNG or WebP file.
bool looksLikeImage(Uint8List b) {
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
    return true;
  }
  const png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];
  if (b.length >= 8 &&
      [for (var i = 0; i < 8; i++) b[i] == png[i]].every((x) => x)) {
    return true;
  }
  return b.length >= 12 &&
      b[0] == 0x52 &&
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x46 &&
      b[8] == 0x57 &&
      b[9] == 0x45 &&
      b[10] == 0x42 &&
      b[11] == 0x50;
}
