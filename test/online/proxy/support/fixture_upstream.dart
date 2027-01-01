import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:hilody/src/playback/data/stream_proxy/range_request.dart';
import 'package:hilody_source_api/testing.dart';

/// One request the fixture saw.
class FixtureRequest {
  FixtureRequest(this.path, this.range, this.headers, {this.query = ''});

  final String path;

  /// The raw query (no `?`).
  final String query;
  final String? range;

  /// Lower-case names, first value.
  final Map<String, String> headers;
}

/// An https server that serves [body] like a media host. Knobs are plain
/// fields set per test; request indexes count from 0.
class FixtureUpstream {
  FixtureUpstream._(this._server, this.body);

  final HttpServer _server;
  final Uint8List body;
  final requests = <FixtureRequest>[];

  /// Answer `200` with the whole body whatever the `Range`.
  bool ignoreRange = false;

  /// No `content-length`: chunked.
  bool omitLength = false;

  /// Answer with `content-encoding: gzip`.
  bool gzip = false;

  /// Answer every ranged request with its first byte only.
  bool tinyRanges = false;

  /// Send only this many bytes of every ranged body, then end it (use with
  /// [omitLength]: the answer still claims the whole range).
  int? shortBodyBytes;

  /// Bytes per write, 0 = all at once, and the pause after each.
  int piece = 0;
  Duration pauseBetweenPieces = Duration.zero;

  /// Stop writing after this many body bytes and hold the socket.
  int? stallAfter;

  int _served = 0;
  int? _resetAt;

  /// The file offset where the last [resetAfter] cut a body, or null.
  int? lastResetOffset;

  /// The first byte of the response that the last [resetAfter] cut, or null.
  int? lastResetRequestStart;

  /// The path of the response that the last [resetAfter] cut, or null.
  String? lastResetPath;

  /// Destroys the socket of the response that carries body byte number
  /// [bytes] (counted from now over all requests), once. The client sees a
  /// connection reset in the middle of a body.
  void resetAfter(int bytes) => _resetAt = _served + bytes;

  /// Completes to let the answers go; until then no head is sent.
  Completer<void>? holdHead;

  /// The first request index [holdHead] applies to.
  int holdFromIndex = 0;

  /// When set, [holdHead] holds only the requests this accepts.
  bool Function(FixtureRequest request)? holdWhere;

  /// The request with index [index] reports [total] as the size of the
  /// file in its `Content-Range`, with a real body.
  void claimTotal(int index, int total) => _claimedTotals[index] = total;

  final _claimedTotals = <int, int>{};

  /// Headers added to the body answer of the request with this index.
  List<(String, String)> Function(int index)? extraHeaders;

  String? Function(FixtureRequest request)? _signature;
  Set<String> _acceptedSignatures = const {};

  /// Answer `403` to every request whose [signature] is not in [accepted].
  /// Null clears the rule.
  void forbidUnless(
    String? Function(FixtureRequest request)? signature,
    Set<String> accepted,
  ) {
    _signature = signature;
    _acceptedSignatures = accepted;
  }

  int? _failStatus;
  int _failTimes = 0;

  /// The next [times] requests (all of them when null) answer [status] with
  /// no body. [times] 0 clears it.
  void failStatus(int status, {int? times}) {
    _failStatus = times == 0 ? null : status;
    _failTimes = times ?? -1;
  }

  final _statuses = <int, ({int code, Map<String, String> headers})>{};
  final _redirects = <String, ({String to, int code})>{};

  static Future<FixtureUpstream> start(Uint8List body) async {
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      proxyServerContext(),
    );
    final fixture = FixtureUpstream._(server, body);
    server.listen((request) {
      unawaited(fixture._serve(request).catchError((Object _) {}));
    }, onError: (_) {});
    return fixture;
  }

  int get port => _server.port;

  /// Sockets the server still holds. The server only notices a client that
  /// left after it answered, so tests assert closing on the client side
  /// ([ProxyHarness.settledSockets]).
  int get openConnections => _server.connectionsInfo().total;

  /// The request with index [index] answers [code] with [headers] and no body.
  void status(int index, int code, [Map<String, String> headers = const {}]) =>
      _statuses[index] = (code: code, headers: headers);

  /// Every request for [path] answers [code] with `Location: to`.
  void redirect(String path, String to, [int code = 302]) =>
      _redirects[path] = (to: to, code: code);

  Future<void> close() => _server.close(force: true);

  Future<void> _serve(HttpRequest request) async {
    final index = requests.length;
    final headers = <String, String>{};
    request.headers.forEach((name, values) => headers[name] = values.first);
    final range = request.headers.value('range');
    final seen = FixtureRequest(
      request.uri.path,
      range,
      headers,
      query: request.uri.query,
    );
    requests.add(seen);
    final hold = holdHead;
    if (hold != null &&
        index >= holdFromIndex &&
        (holdWhere?.call(seen) ?? true)) {
      await hold.future;
    }
    final response = request.response..persistentConnection = false;
    final sign = _signature;
    if (sign != null && !_acceptedSignatures.contains(sign(seen))) {
      response.statusCode = 403;
      return response.close();
    }
    final failing = _failStatus;
    if (failing != null && _failTimes != 0) {
      if (_failTimes > 0) _failTimes--;
      response.statusCode = failing;
      return response.close();
    }
    final forced = _statuses[index];
    if (forced != null) {
      response.statusCode = forced.code;
      forced.headers.forEach(response.headers.set);
      return response.close();
    }
    final redirect = _redirects[request.uri.path];
    if (redirect != null) {
      response.statusCode = redirect.code;
      response.headers.set('location', redirect.to);
      return response.close();
    }
    for (final (name, value)
        in extraHeaders?.call(index) ?? const <(String, String)>[]) {
      response.headers.add(name, value);
    }
    return _body(response, range, request.uri.path, _claimedTotals[index]);
  }

  Future<void> _body(
    HttpResponse response,
    String? rangeHeader,
    String path, [
    int? claimedTotal,
  ]) async {
    final asked = RangeRequest.parse(rangeHeader);
    var start = 0;
    var end = body.length - 1;
    if (ignoreRange || !asked.partial) {
      response.statusCode = 200;
    } else {
      final span = asked.within(body.length);
      if (span == null) {
        response.statusCode = 416;
        response.headers.set('content-range', 'bytes */${body.length}');
        return response.close();
      }
      start = span.start;
      end = tinyRanges ? span.start : span.end;
      response.statusCode = 206;
      response.headers.set(
        'content-range',
        'bytes $start-$end/${claimedTotal ?? body.length}',
      );
    }
    var slice = Uint8List.sublistView(body, start, end + 1);
    final shortTo = shortBodyBytes;
    if (shortTo != null && shortTo < slice.length) {
      slice = Uint8List.sublistView(slice, 0, shortTo);
    }
    if (gzip) {
      response.headers.set('content-encoding', 'gzip');
      slice = Uint8List.fromList(GZipCodec().encode(slice));
    }
    if (!omitLength && !gzip) response.contentLength = slice.length;
    final step = piece > 0 ? piece : slice.length;
    final stopAt = stallAfter;
    for (var at = 0; at < slice.length; at += step) {
      final next = at + step > slice.length ? slice.length : at + step;
      if (stopAt != null && next > stopAt) {
        response.add(Uint8List.sublistView(slice, at, stopAt));
        await response.flush();
        // Hold the socket until the client drops it.
        return response.done.then((_) {}, onError: (_) {});
      }
      final resetAt = _resetAt;
      if (resetAt != null && _served + (next - at) >= resetAt) {
        final take = resetAt - _served;
        _resetAt = null;
        lastResetOffset = start + at + take;
        lastResetRequestStart = start;
        lastResetPath = path;
        if (take > 0) {
          response.add(Uint8List.sublistView(slice, at, at + take));
          await response.flush();
        }
        final socket = await response.detachSocket(writeHeaders: take == 0);
        socket.destroy();
        return;
      }
      _served += next - at;
      response.add(Uint8List.sublistView(slice, at, next));
      await response.flush();
      if (pauseBetweenPieces > Duration.zero) {
        // reuse-ok: test-real-sleep: simulated-latency: the fixture server pauses between pieces, as a slow upstream
        await Future<void>.delayed(pauseBetweenPieces);
      }
    }
    await response.close();
  }
}
