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

/// One segment holds ceil(10 s x 44100 / 1024) = 431 AAC frames, i.e. 441 344
/// ticks = 10.007846 s. Like SoundCloud, the playlist's EXTINF is that exact
/// frame duration, so the sum of EXTINF is the media length mpv reports.
const hlsSegmentTicks = 441344;
const hlsFramesPerSegment = 431;
const hlsSegmentSeconds = hlsSegmentTicks / 44100;

/// The slot (segment index) that holds [seconds] of the track.
int hlsSlotOfSecond(num seconds) => seconds ~/ hlsSegmentSeconds;

/// A track of [segments] segments: its length.
Duration hlsLength(int segments) => Duration(
  microseconds: (segments * hlsSegmentTicks * 1000000 / 44100).round(),
);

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

  /// Paths that answer `403` (a signed link that went stale).
  final forbidden = <String>{};

  /// Paths whose answer waits this long before it starts.
  final delays = <String, Duration>{};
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
    final wait = delays[path];
    if (wait != null) await Future<void>.delayed(wait);
    final build = routes[path];
    if (forbidden.contains(path)) {
      response.statusCode = 403;
      return response.close();
    }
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
      utf8.encode(
        mediaText(
          segments: segments,
          seconds: hlsSegmentSeconds.toStringAsFixed(6),
        ),
      ),
    );
    final init = buildInit();
    routes['/$id/media.m3u8'] = () => playlist;
    routes['/$id/init.mp4'] = () => init;
    for (var k = 0; k < segments; k++) {
      routes['/$id/seg/$k.m4s'] = () => segment?.call(k) ?? hlsSegment(k);
    }
  }

  /// How many times [path] was asked for.
  int hitsOf(String path) => hits.where((h) => h.path == path).length;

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
