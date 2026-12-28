import 'dart:io';

import 'package:logging/logging.dart';
import 'package:shelf/shelf.dart';

import '../../../../playback/data/stream_proxy/body_pump.dart';
import '../../../../playback/data/stream_proxy/body_stream.dart';
import '../../../../playback/data/stream_proxy/playthrough.dart';
import '../../../../playback/data/stream_proxy/proxy_answer.dart';
import '../../../../playback/data/stream_proxy/proxy_token.dart';
import '../../../../playback/data/stream_proxy/range_request.dart';
import '../../../../playback/data/stream_proxy/stream_hub.dart';
import 'cloud_proxy_paths.dart';

final _log = Logger('cloud.proxy');

/// Hub lookup needed by [CloudRouteHandler].
abstract interface class CloudRouteHub implements StreamHub {
  Playthrough? lookup(String url);
}

/// Shelf handler for `source-cloud/<uid>/<trackId>` behind `preCheck`.
///
/// Serves `GET` and `HEAD` from the opened playthrough's sniffed format and
/// byte length through [BodyPump]. Logs carry only account uid, HTTP status
/// and byte offsets — never locators, URLs or credentials.
class CloudRouteHandler {
  CloudRouteHandler({
    required this.hub,
    required this.token,
    required this.port,
  });

  final CloudRouteHub hub;
  final ProxyToken token;
  final int? Function() port;

  var _bodies = 0;
  int get openBodies => _bodies;

  Future<Response> call(Request request, Uri uri) async {
    try {
      final target = matchCloudProxyPath(
        uri.pathSegments,
        uri.path,
        token: token.value,
      );
      if (target == null) return emptyAnswer(HttpStatus.notFound);
      return await _serve(request, target);
    } on Object catch (e) {
      _log.warning('cloud route handler failed (${e.runtimeType})');
      return Response(HttpStatus.badGateway);
    }
  }

  Future<Response> _serve(Request request, CloudProxyTarget target) async {
    final bound = port();
    if (bound == null) return emptyAnswer(HttpStatus.notFound);
    final url = buildCloudProxyUrl(
      bound,
      token.value,
      target.uid,
      target.trackId,
    ).toString();
    if (!await hub.canServe(url)) return emptyAnswer(HttpStatus.notFound);
    final p = hub.lookup(url);
    final format = p?.format;
    if (p == null ||
        p.ended ||
        p.refs <= 0 ||
        p.dead != null ||
        format == null) {
      return emptyAnswer(HttpStatus.notFound);
    }
    final isGet = request.method == 'GET';
    final limits = hub.limits;
    final range = RangeRequest.parse(request.headers['range']);
    final span = range.within(p.total);
    if (span == null) {
      _log.info('${request.method} ${target.uid} 416 */${p.total}');
      return unsatisfiableAnswer(p.total);
    }
    final status = range.partial ? HttpStatus.partialContent : HttpStatus.ok;
    _log.info(
      '${request.method} ${target.uid} $status '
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
    _bodies++;
    void closed() => _bodies--;
    final pump = BodyPump(
      hub,
      p,
      from: span.start,
      end: span.end,
      onClosed: closed,
    );
    return mediaAnswer(status, headers, pump.stream);
  }
}
