import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import '../../test/online/proxy/hls/support/fmp4_builder.dart';
import '../../test/online/proxy/hls/support/hls_fixtures.dart' show mediaText;
import '../../test/online/proxy/support/proxy_cert.dart';

/// One clock for the origin's request log and the proxy's log lines, so a
/// test can order "the proxy GET" and "the upstream fetch" it caused.
final hlsClock = Stopwatch()..start();

/// 10 s of 44.1 kHz AAC in timescale units, and the frames that fill them.
const hlsSegmentTicks = 441000;
const hlsFramesPerSegment = 430;

/// One upstream request: the path and when it arrived on [hlsClock].
typedef OriginHit = ({String path, int atUs});

/// The segment `k` of a fake track: valid fMP4 (`styp`, `sidx`, `moof`,
/// `mdat`) of about 645 KB, i.e. 64 KB per second of audio.
Uint8List hlsSegment(int k) => buildSegment(
  tfdt: k * hlsSegmentTicks,
  frames: hlsFramesPerSegment,
  frameBytes: 1500,
);

/// An https origin on loopback for the HLS tests: paths are built when asked
/// (a 371-segment mix is 240 MB and is never held), every request is logged,
/// and a path nobody registered is `404` and listed in [unknown].
class HlsOrigin {
  HlsOrigin._(this._server);

  final HttpServer _server;
  final routes = <String, Uint8List Function()>{};
  final hits = <OriginHit>[];

  /// Paths asked for that no route serves (a crafted segment must never make
  /// mpv or the proxy reach one).
  final unknown = <String>[];

  int get port => _server.port;

  static Future<HlsOrigin> start() async {
    final server = await HttpServer.bindSecure(
      InternetAddress.loopbackIPv4,
      0,
      proxyServerContext(),
    );
    final origin = HlsOrigin._(server);
    server.listen((r) => unawaited(origin._serve(r).catchError((Object _) {})));
    return origin;
  }

  Future<void> _serve(HttpRequest request) async {
    final path = request.uri.path;
    hits.add((path: path, atUs: hlsClock.elapsedMicroseconds));
    final response = request.response..persistentConnection = false;
    final build = routes[path];
    if (build == null) {
      unknown.add(path);
      response.statusCode = 404;
      return response.close();
    }
    final body = build();
    response
      ..statusCode = 200
      ..contentLength = body.length
      ..add(body);
    await response.close();
  }

  /// Registers track [id]: [segments] of 10 s behind `/<id>/media.m3u8`.
  /// [segment] replaces the bytes of a segment (a crafted one).
  void addTrack(String id, int segments, {Uint8List Function(int k)? segment}) {
    final playlist = Uint8List.fromList(
      utf8.encode(mediaText(segments: segments)),
    );
    final init = buildInit();
    routes['/$id/media.m3u8'] = () => playlist;
    routes['/$id/init.mp4'] = () => init;
    for (var k = 0; k < segments; k++) {
      routes['/$id/seg/$k.m4s'] = () => segment?.call(k) ?? hlsSegment(k);
    }
  }

  /// The segment fetches of track [id] that arrived at or after [atUs], as
  /// (index, arrival), in arrival order.
  List<({int k, int atUs})> segmentsAfter(String id, int atUs) {
    final pattern = RegExp('^/${RegExp.escape(id)}/seg/(\\d+)\\.m4s\$');
    return [
      for (final h in hits)
        if (h.atUs >= atUs && pattern.hasMatch(h.path))
          (k: int.parse(pattern.firstMatch(h.path)!.group(1)!), atUs: h.atUs),
    ];
  }

  Future<void> close() => _server.close(force: true);
}
