import 'dart:isolate';
import 'dart:typed_data';

import 'package:logging/logging.dart';

import '../../../../foundation/result.dart';
import '../../../../plugins/data/net/plugin_http.dart';
import '../../../../foundation/async/cancel_token.dart';
import '../../../domain/contract/stream_answer.dart';
import '../../../../playback/domain/remote_playback.dart';
import '../../../domain/hls/hls_lines.dart';
import '../../../domain/hls/hls_playlist_parser.dart';
import '../install_view.dart';
import '../../../../playback/data/stream_proxy/proxy_limits.dart';
import '../upstream_fetch.dart' show UpstreamResult;
import '../upstream_judge.dart';
import 'hls_failure.dart';
import 'hls_fetch.dart';
import 'hls_raw_check.dart';
import 'hls_timing.dart';

final _log = Logger('online.proxy');

/// Bodies above this are parsed on another isolate.
const hlsInlineParseBytes = 64 * 1024;

/// A media playlist of the stream and where it was read.
class LoadedMedia {
  const LoadedMedia(this.media, this.url, this.hasGap);

  final HlsMediaPlaylist media;

  /// The final URL of the playlist: segment URIs were resolved against it.
  final Uri url;

  /// The playlist holds `EXT-X-GAP`, which the parser does not model.
  final bool hasGap;

  @override
  String toString() => 'LoadedMedia(${media.segments.length} segments)';
}

/// Result of parsing one body. Plain data, so it crosses isolates.
sealed class ParseOutcome {
  const ParseOutcome();
}

final class ParseOk extends ParseOutcome {
  const ParseOk(this.playlist, this.hasGap);

  final HlsPlaylist playlist;
  final bool hasGap;
}

final class ParseRefused extends ParseOutcome {
  const ParseRefused(this.kind, {this.unexpected});

  final HlsRefusalKind kind;

  /// Runtime type name of an unexpected error (a parser bug, an isolate that
  /// failed), never its message: that can hold parsed text.
  final String? unexpected;
}

/// Parses [bytes] read from [base]; never throws.
ParseOutcome parseHlsBody(Uint8List bytes, Uri base) {
  try {
    final playlist = parseHlsPlaylist(bytes, base);
    final gap =
        playlist is HlsMediaPlaylist &&
        lexHlsPlaylist(bytes).any((l) => l is HlsTag && l.name == 'EXT-X-GAP');
    return ParseOk(playlist, gap);
  } on HlsRefusal catch (e) {
    return ParseRefused(e.kind);
  } on Object catch (e) {
    return ParseRefused(HlsRefusalKind.invalid, unexpected: '${e.runtimeType}');
  }
}

/// [parseHlsBody], on a short-lived isolate when [bytes] is large. The
/// closure holds only the bytes and the base URI.
Future<ParseOutcome> parseHlsBodyOffThread(Uint8List bytes, Uri base) async {
  final clock = Stopwatch()..start();
  ParseOutcome outcome;
  if (bytes.length <= hlsInlineParseBytes) {
    outcome = parseHlsBody(bytes, base);
  } else {
    try {
      outcome = await Isolate.run(() => parseHlsBody(bytes, base));
    } on Object catch (e) {
      outcome = ParseRefused(
        HlsRefusalKind.invalid,
        unexpected: '${e.runtimeType}',
      );
    }
  }
  if (outcome case ParseRefused(:final unexpected?)) {
    _log.warning('hls parse failed ($unexpected)');
  }
  _log.fine('hls parse ${clock.elapsedMilliseconds} ms, ${bytes.length} B');
  return outcome;
}

/// Fetches and parses the audio media playlist of [answer]: the playlist
/// itself, or the variant a master picks (a master behind a master is
/// invalid). Every derived URI is judged against the install: one refused
/// refuses the stream (`blockedHost`). Each step takes at most `left()`. The
/// failure is ready to record, null when cancelled.
Future<UpstreamResult<LoadedMedia>> loadHlsMedia(
  StreamAnswer answer,
  InstallView view, {
  required PluginHttpClient client,
  required ProxyLimits limits,
  required DateTime Function() clock,
  required CancelToken cancel,
  required Duration Function() left,
}) async {
  final site = view.site;
  RemoteFailure refused(HlsRefusalKind kind) => failureOfHlsRefusal(kind, site);
  var url = answer.url;
  var name = 'playlist';
  bool? mediaRaw;
  // The playlist, then at most the media playlist a master points to.
  for (var depth = 0; depth < 2; depth++) {
    final budget = left();
    if (budget <= Duration.zero) return Err(failureOfHlsTimeout(site));
    final timer = Stopwatch()..start();
    final got = await fetchWhole(
      url,
      answer.headers,
      originHost: answer.url.host,
      site: site,
      client: client,
      limits: limits,
      cap: limits.maxPlaylistBytes,
      deadline: budget,
      cancel: cancel,
    );
    if (got is! WholeOk) {
      final took = timer.elapsed;
      return Err(failureOfWhole(got, name, site, clock, took: took));
    }
    // What a playlist names is requested with the plugin's headers, so the
    // playlist itself must come from a declared host, redirects included.
    if (judgeKnownUrl(got.finalUrl, site) == null) {
      return Err(refused(HlsRefusalKind.blockedHost));
    }
    final outcome = await parseHlsBodyOffThread(got.bytes, got.finalUrl);
    if (cancel.isCancelled) return const Err(null);
    if (outcome is! ParseOk) {
      return Err(refused((outcome as ParseRefused).kind));
    }
    final playlist = outcome.playlist;
    switch (playlist) {
      case HlsMediaPlaylist():
        logHlsRaw(
          got.bytes,
          got.finalUrl,
          playlist,
          depth == 0 ? null : mediaRaw,
          maxBytes: hlsInlineParseBytes,
        );
        logHlsTiming(
          'media',
          timer.elapsedMilliseconds,
          note: '(${playlist.segments.length} seg)',
        );
        if (!_derivedAllowed(playlist, site)) {
          return Err(refused(HlsRefusalKind.blockedHost));
        }
        return Ok(LoadedMedia(playlist, got.finalUrl, outcome.hasGap));
      case HlsMasterPlaylist():
        if (depth > 0) return Err(refused(HlsRefusalKind.invalid));
        logHlsTiming('master', timer.elapsedMilliseconds);
        try {
          url = chooseHlsVariant(playlist);
        } on HlsRefusal catch (e) {
          return Err(refused(e.kind));
        }
        if (judgeKnownUrl(url, site) == null) {
          return Err(refused(HlsRefusalKind.blockedHost));
        }
        // A log line only: not worth lexing a large master on this isolate.
        mediaRaw = got.bytes.length > hlsInlineParseBytes
            ? null
            : rawEqualOf(got.bytes, got.finalUrl, url);
        name = 'media';
    }
  }
  return Err(refused(HlsRefusalKind.invalid));
}

/// Whether every URI [media] derives (segments, init sections, keys) is one
/// the install may request. The verdict depends only on scheme and
/// authority, so each one is judged once.
bool _derivedAllowed(HlsMediaPlaylist media, UpstreamSite site) {
  final seen = <String>{};
  bool ok(Uri? uri) {
    if (uri == null) return true;
    if (!seen.add('${uri.scheme}://${uri.authority}')) return true;
    return judgeKnownUrl(uri, site) != null;
  }

  for (final s in media.segments) {
    if (!ok(s.uri) || !ok(s.init?.uri) || !ok(s.key?.uri)) return false;
    if (!ok(s.init?.key?.uri)) return false;
  }
  return true;
}
