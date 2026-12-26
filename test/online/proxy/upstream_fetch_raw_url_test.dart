import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/online/data/proxy/upstream_fetch.dart';
import 'package:hilody/src/online/domain/hls/hls_values.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';

import 'package:hilody_source_api/testing.dart';

import 'support/proxy_harness.dart' show testSite;
import 'support/proxy_net.dart';

/// A TLS server on a raw socket: it records each request line as received.
/// Dart's own `HttpServer` parses and normalises the path, so it cannot show
/// what the client wrote.
class _RawTls {
  _RawTls._(this._server);

  final SecureServerSocket _server;
  final lines = <String>[];

  int get port => _server.port;

  static Future<_RawTls> start() async {
    final server = await SecureServerSocket.bind(
      InternetAddress.loopbackIPv4,
      0,
      proxyServerContext(),
    );
    final raw = _RawTls._(server);
    server.listen((socket) {
      final seen = StringBuffer();
      socket.listen((data) {
        seen.write(latin1.decode(data));
        final text = seen.toString();
        if (!text.contains('\r\n\r\n')) return;
        raw.lines.add(text.split('\r\n').first);
        socket.add(
          latin1.encode(
            'HTTP/1.1 206 Partial Content\r\ncontent-length: 0\r\n'
            'connection: close\r\n\r\n',
          ),
        );
        socket.close();
      }, onError: (_) {});
    });
    return raw;
  }

  Future<void> close() => _server.close();
}

void main() {
  late _RawTls server;
  setUp(() async => server = await _RawTls.start());
  tearDown(() => server.close());

  Future<UpstreamOpen> open(Uri url) async {
    final net = proxyTestClient(() => server.port);
    final result = await openFollowing(
      url,
      const {},
      (start: 0, end: 99),
      site: testSite,
      headerOrigin: 'https://stream.example.test',
      client: net.client,
      limits: const ProxyLimits(),
      deadline: const Duration(seconds: 5),
      cancel: CancelToken(),
    );
    return (result as Ok<UpstreamOpen, Object?>).value;
  }

  final base = Uri.parse('https://stream.example.test/a/index.m3u8');

  test('a playlist URL reaches the wire as the playlist wrote it', () async {
    final url = resolveHlsUri(base, 'seg%7e.ts?s=%7e|^&x=%2f');
    final got = await open(url);
    expect(server.lines.single, 'GET /a/seg%7e.ts?s=%7e|^&x=%2f HTTP/1.1');
    expect(got.finalUrl.toString(), url.toString());
    expect(got.finalUrl.path, '/a/seg%7e.ts');
    await got.handle.close();
  });

  test('an absolute playlist line keeps its text too', () async {
    final url = resolveHlsUri(
      base,
      'https://cdn.example.test/p%7Eq/%2f%2F?k=%ab{}',
    );
    final got = await open(url);
    expect(server.lines.single, 'GET /p%7Eq/%2f%2F?k=%ab{} HTTP/1.1');
    await got.handle.close();
  });

  test('a plain Uri is still normalised by Dart', () async {
    final got = await open(
      Uri.parse('https://stream.example.test/a%7eb?q=%2f'),
    );
    expect(server.lines.single, 'GET /a~b?q=%2F HTTP/1.1');
    await got.handle.close();
  });
}
