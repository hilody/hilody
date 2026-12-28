import 'dart:io';

import 'package:logging/logging.dart';
import 'package:shelf/shelf.dart';

import '../../../playback/data/stream_proxy/body_pump.dart';
import '../../../playback/data/stream_proxy/body_stream.dart';
import 'hls/hls_body_pump.dart';
import 'playthroughs.dart';
import '../../../playback/data/stream_proxy/proxy_answer.dart';
import 'proxy_paths.dart';
import '../../../playback/data/stream_proxy/proxy_token.dart';
import '../../../playback/data/stream_proxy/range_request.dart';

final _log = Logger('online.proxy');

/// The shelf side of the proxy, behind `preCheck`: answers `GET` and `HEAD`
/// of an opened stream with `200`, `206` or `416`, from the playthrough's
/// total and sniffed format. Nothing a plugin or upstream says reaches the
/// headers.
class ProxyHandler {
  ProxyHandler({required this.hub, required this.token, required this.port});

  final Playthroughs hub;
  final ProxyToken token;

  /// The port the server is bound to now.
  final int? Function() port;

  var _bodies = 0;

  /// Bodies being sent, all URLs.
  int get openBodies => _bodies;

  /// Never throws: a failure is a `502` and its type in the log.
  Future<Response> call(Request request, Uri uri) async {
    try {
      final target = matchProxyPath(
        uri.pathSegments,
        uri.path,
        token: token.value,
      );
      if (target == null) return emptyAnswer(HttpStatus.notFound);
      return await _serve(request, target);
    } on Object catch (e) {
      _log.warning('handler failed (${e.runtimeType})');
      return Response(HttpStatus.badGateway);
    }
  }

  Future<Response> _serve(Request request, ProxyTarget t) async {
    final bound = port();
    final url = bound == null || t.itemId == '.' || t.itemId == '..'
        ? null
        : canonicalProxyUrl(
            buildProxyUrl(bound, token.value, t.installId, t.gen, t.itemId),
          );
    // A lock, a drop or an unknown gate is recorded before this says no.
    if (url == null || !await hub.servableNow(url)) {
      return emptyAnswer(HttpStatus.notFound);
    }
    final p = hub.lookup(url);
    final format = p?.format;
    if (p == null || p.ended || format == null) {
      return emptyAnswer(HttpStatus.notFound);
    }
    final isGet = request.method == 'GET';
    final limits = hub.limits;
    final range = RangeRequest.parse(request.headers['range']);
    final span = range.within(p.total);
    if (span == null) {
      _log.info('${request.method} ${t.installId} 416 */${p.total}');
      return unsatisfiableAnswer(p.total);
    }
    final status = range.partial ? HttpStatus.partialContent : HttpStatus.ok;
    _log.info(
      '${request.method} ${t.installId} $status '
      '${span.start}-${span.end}/${p.total}',
    );
    final headers = mediaHeaders(
      format: format,
      start: span.start,
      end: span.end,
      total: p.total,
      partial: range.partial,
    );
    if (!isGet) return mediaAnswer(status, headers, null);
    // The newest request is the one mpv reads: it is never the one refused.
    p.makeRoomForBody(limits.maxBodiesPerUrl);
    if (_bodies >= limits.maxBodies) {
      recordServerFull(hub, p, span.start);
      return emptyAnswer(HttpStatus.serviceUnavailable);
    }
    // The body counts from here to its end: the next request sees it.
    _bodies++;
    void closed() => _bodies--;
    final BodyStream pump = p.hls != null
        ? HlsBodyPump(hub, p, from: span.start, end: span.end, onClosed: closed)
        : BodyPump(hub, p, from: span.start, end: span.end, onClosed: closed);
    return mediaAnswer(status, headers, pump.stream);
  }
}
