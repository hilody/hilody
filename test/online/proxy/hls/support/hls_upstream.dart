import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:kanaru/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:kanaru/src/playback/data/stream_proxy/range_request.dart';
import 'package:kanaru/src/plugins/data/net/plugin_http.dart';

import '../../../../support/async_settle.dart';
import '../../support/fixture_upstream.dart' show FixtureRequest;
import '../../support/proxy_cert.dart';
import '../../support/proxy_net.dart';

/// An https fake of an HLS origin on loopback: `/master.m3u8`,
/// `/media.m3u8`, `/init.mp4`, `/seg/<i>.m4s`, `/key`, any path set with
/// [put] / [text]. Knobs are plain fields; the pinned [client] sends every
/// dial to this server, so URLs use the `*.example.test` names.
class HlsUpstream {
  HlsUpstream._(this._server) {
    final net = proxyTestClient(() => _server.port);
    client = net.client;
    sockets = net.dialer;
  }

  final HttpServer _server;
  late final PluginHttpClient client;
  late final SocketTracker sockets;

  final bodies = <String, Uint8List>{};
  final requests = <FixtureRequest>[];

  /// Answer `200` with the whole body whatever the `Range`.
  bool ignoreRange = false;

  /// Answer every ranged request with the first `len` bytes and this
  /// `content-range` (a server that caps range answers).
  ({int len, String range})? cutShort;

  /// No `content-length`: chunked.
  bool omitLength = false;

  /// Answer with `content-encoding: gzip`.
  bool gzip = false;

  /// `content-length` header to send instead of the real length.
  int? lieLength;

  /// Stop writing after this many body bytes and hold the socket.
  int? stallAfter;

  /// Status codes the next requests of a path get, one each, in order; after
  /// them the path answers as usual (a transient failure that clears).
  final failures = <String, List<int>>{};

  /// Answers for a path wait for these before the head goes out.
  final holds = <String, Completer<void>>{};
  final _answers = <String, ({int code, Map<String, String> headers})>{};

  static Future<HlsUpstream> start() async => HlsUpstream._(
    await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      proxyServerContext(),
    ),
  )._listen();

  HlsUpstream _listen() {
    _server.listen((r) => unawaited(_serve(r).catchError((Object _) {})));
    return this;
  }

  void put(String path, List<int> body) =>
      bodies[path] = Uint8List.fromList(body);
  void text(String path, String body) => put(path, utf8.encode(body));

  /// Every request for [path] answers [code] with [headers] and no body.
  void answer(
    String path,
    int code, [
    Map<String, String> headers = const {},
  ]) => _answers[path] = (code: code, headers: headers);

  /// Requests that reached [path].
  int hits(String path) => requests.where((r) => r.path == path).length;

  /// Sockets the client has not closed yet (waits up to five seconds).
  Future<int> settledSockets() async {
    await until(
      () => sockets.openSockets == 0,
      timeout: const Duration(seconds: 5),
      interval: const Duration(milliseconds: 20),
      what: 'the client to close its sockets',
    );
    return sockets.openSockets;
  }

  Future<void> close() async {
    for (final hold in holds.values) {
      if (!hold.isCompleted) hold.complete();
    }
    await _server.close(force: true);
  }

  /// Small limits for tests that wait on stalls.
  static const quick = ProxyLimits(stall: Duration(milliseconds: 300));

  Future<void> _serve(HttpRequest request) async {
    final headers = <String, String>{};
    request.headers.forEach((n, v) => headers[n] = v.first);
    final path = request.uri.path;
    requests.add(FixtureRequest(path, request.headers.value('range'), headers));
    await holds[path]?.future;
    final response = request.response..persistentConnection = false;
    final queued = failures[path];
    if (queued != null && queued.isNotEmpty) {
      response.statusCode = queued.removeAt(0);
      return response.close();
    }
    final forced = _answers[path];
    final body = bodies[path];
    if (forced != null || body == null) {
      response.statusCode = forced?.code ?? 404;
      forced?.headers.forEach(response.headers.set);
      return response.close();
    }
    var slice = body;
    final asked = RangeRequest.parse(request.headers.value('range'));
    final cut = cutShort;
    if (cut != null && asked.partial) {
      response.statusCode = 206;
      response.headers.set('content-range', cut.range);
      slice = Uint8List.sublistView(body, 0, cut.len);
    } else if (ignoreRange || !asked.partial) {
      response.statusCode = 200;
    } else {
      final span = asked.within(body.length)!;
      response.statusCode = 206;
      response.headers.set(
        'content-range',
        'bytes ${span.start}-${span.end}/${body.length}',
      );
      slice = Uint8List.sublistView(body, span.start, span.end + 1);
    }
    if (gzip) {
      response.headers.set('content-encoding', 'gzip');
      slice = Uint8List.fromList(GZipCodec().encode(slice));
    }
    if (!omitLength && !gzip) {
      response.contentLength = lieLength ?? slice.length;
    }
    final stop = stallAfter;
    if (stop != null && stop < slice.length) {
      response.add(Uint8List.sublistView(slice, 0, stop));
      await response.flush();
      return response.done.then((_) {}, onError: (_) {});
    }
    response.add(slice);
    await response.close();
  }
}
