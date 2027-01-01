import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/playback/data/stream_proxy/range_request.dart';
import 'package:hilody/src/plugins/data/net/plugin_http.dart';
import 'package:hilody_source_api/testing.dart' show proxyServerContext;
import 'package:pointycastle/export.dart';

import '../../../../support/async_settle.dart';
import '../../support/fixture_upstream.dart' show FixtureRequest;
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

  /// `cache-control` of the answer to a path.
  final cacheControl = <String, String>{};

  /// Answer every ranged request with the first `len` bytes and this
  /// `content-range` (a server that caps range answers).
  ({int len, String range})? cutShort;

  /// No `content-length`: chunked.
  bool omitLength = false;

  /// Answer with `content-encoding: gzip`.
  bool gzip = false;

  /// Extra `content-encoding` headers, sent as they are (the body is not
  /// changed).
  var encodings = <String>[];

  /// `content-length` header to send instead of the real length.
  int? lieLength;

  /// Stop writing after this many body bytes and hold the socket.
  int? stallAfter;

  /// Status codes the next requests of a path get, one each, in order; after
  /// them the path answers as usual (a transient failure that clears).
  final failures = <String, List<int>>{};

  /// Answers for a path wait for these before the head goes out.
  final holds = <String, Completer<void>>{};

  /// Paths that answer 403 unless the request's `cookie` header matches.
  final requireCookie = <String, String>{};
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
    final neededCookie = requireCookie[path];
    if (neededCookie != null && headers['cookie'] != neededCookie) {
      response.statusCode = 403;
      return response.close();
    }
    final forced = _answers[path];
    final body = bodies[path];
    if (forced != null || body == null) {
      response.statusCode = forced?.code ?? 404;
      forced?.headers.forEach(response.headers.set);
      return response.close();
    }
    if (cacheControl[path] case final value?) {
      response.headers.set('cache-control', value);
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
    for (final encoding in encodings) {
      response.headers.add('content-encoding', encoding);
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

/// Encrypts [plain] with AES-128-CBC + PKCS7 for encrypted HLS test fixtures.
Uint8List encryptAes128Cbc(Uint8List key, Uint8List iv, List<int> plain) {
  final pad = 16 - (plain.length % 16);
  final padded = Uint8List(plain.length + pad)
    ..setRange(0, plain.length, plain)
    ..fillRange(plain.length, plain.length + pad, pad);
  final cipher = CBCBlockCipher(AESEngine())
    ..init(true, ParametersWithIV(KeyParameter(key), iv));
  final out = Uint8List(padded.length);
  for (var offset = 0; offset < padded.length; offset += 16) {
    cipher.processBlock(padded, offset, out, offset);
  }
  return out;
}

/// Populates [up] with a Niconico-shaped encrypted stream:
/// - master and audio media playlist + AES-128 key on the answer host
///   (`stream.example.test`), requiring `cookie: [cookie]`;
/// - `EXT-X-MAP` init and encrypted segments on `cdn.example.test` (no cookie
///   needed).
///
/// When [explicitIv] is provided, the playlist carries `IV=0x...` and every
/// segment is encrypted under that IV; otherwise each segment `k` is encrypted
/// under the derived big-endian IV `mediaSequence + k`.
void mountEncryptedWorld(
  HlsUpstream up, {
  required Uint8List key,
  required List<int> init,
  required List<int> Function(int k) plainSegment,
  int segments = 4,
  int mediaSequence = 0,
  String cookie = 'domand_bid=test-session',
  String keyPath = '/key',
  Uint8List? explicitIv,
}) {
  String hexOf(Uint8List bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  Uint8List ivFor(int k) {
    if (explicitIv != null) return explicitIv;
    final iv = Uint8List(16);
    var n = mediaSequence + k;
    for (var i = 15; i >= 8 && n > 0; i--) {
      iv[i] = n & 0xFF;
      n >>= 8;
    }
    return iv;
  }

  final ivAttr = explicitIv == null ? '' : ',IV=0x${hexOf(explicitIv)}';
  final media = StringBuffer('#EXTM3U\n#EXT-X-VERSION:6\n')
    ..write('#EXT-X-TARGETDURATION:60\n#EXT-X-PLAYLIST-TYPE:VOD\n')
    ..write('#EXT-X-MEDIA-SEQUENCE:$mediaSequence\n')
    ..write('#EXT-X-MAP:URI="https://cdn.example.test/init.mp4"\n')
    ..write(
      '#EXT-X-KEY:METHOD=AES-128,'
      'URI="https://stream.example.test$keyPath"$ivAttr\n',
    );
  for (var k = 0; k < segments; k++) {
    media.write('#EXTINF:10.000,\nhttps://cdn.example.test/seg/$k.m4s\n');
    up.put('/seg/$k.m4s', encryptAes128Cbc(key, ivFor(k), plainSegment(k)));
  }
  media.write('#EXT-X-ENDLIST\n');

  up.text(
    '/master.m3u8',
    '#EXTM3U\n'
        '#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID="a",NAME="main",DEFAULT=YES,'
        'URI="audio.m3u8"\n'
        '#EXT-X-STREAM-INF:BANDWIDTH=900000,CODECS="avc1.4d401f,mp4a.40.2",'
        'AUDIO="a"\nvideo.m3u8\n',
  );
  up.text('/audio.m3u8', media.toString());
  up.put(keyPath, key);
  up.put('/init.mp4', init);
  up.requireCookie['/master.m3u8'] = cookie;
  up.requireCookie['/audio.m3u8'] = cookie;
  up.requireCookie[keyPath] = cookie;
}
