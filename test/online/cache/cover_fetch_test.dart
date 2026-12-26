import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/online/data/cache/cover_fetch.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/online/data/proxy/upstream_judge.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';

import '../proxy/hls/support/hls_upstream.dart';
import '../proxy/support/proxy_harness.dart' show testSite;
import 'cover_cache_support.dart';

void main() {
  late HlsUpstream up;
  setUp(() async => up = await HlsUpstream.start());
  tearDown(() => up.close());

  Future<Result<Uint8List, CoverFetchFailure>> fetch(
    String url, {
    CancelToken? cancel,
    ProxyLimits limits = const ProxyLimits(),
    UpstreamSite site = testSite,
  }) => fetchCover(
    url,
    site: site,
    client: up.client,
    cancel: cancel ?? CancelToken(),
    limits: limits,
  );

  CoverFetchFailure? failureOf(Result<Uint8List, CoverFetchFailure> r) =>
      switch (r) {
        Err(:final error) => error,
        Ok() => null,
      };

  const url = 'https://stream.example.test/a';

  test('a cover under the cap comes back whole', () async {
    final body = jpegBytes(900);
    up.put('/a', body);
    final r = await fetch(url);
    expect((r as Ok<Uint8List, CoverFetchFailure>).value, body);
    expect(await up.settledSockets(), 0);
  });

  test('a link with user info or another scheme opens no connection', () async {
    up.put('/a', jpegBytes());
    for (final bad in [
      'https://u:p@stream.example.test/a',
      'file://stream.example.test/a',
    ]) {
      expect(failureOf(await fetch(bad)), CoverFetchFailure.refused);
    }
    expect(up.requests, isEmpty);
    expect(up.sockets.openSockets, 0);
  });

  test('a link that is not a web address is refused', () async {
    expect(failureOf(await fetch('not a url')), CoverFetchFailure.refused);
    expect(
      failureOf(await fetch('http://stream.example.test/a')),
      CoverFetchFailure.blockedAddress,
    );
    expect(up.requests, isEmpty);
  });

  test('a redirect that leaves https is refused', () async {
    up.answer('/a', 302, {'location': 'http://cdn.example.test/x'});
    expect(failureOf(await fetch(url)), CoverFetchFailure.refused);
    expect(await up.settledSockets(), 0);
  });

  test('a redirect to another host is followed', () async {
    final body = jpegBytes(300);
    up.put('/b', body);
    up.answer('/a', 302, {'location': 'https://cdn.example.test/b'});
    final r = await fetch(url);
    expect((r as Ok<Uint8List, CoverFetchFailure>).value, body);
  });

  // Plain http to a public address is refused by the link rules above and, at
  // the socket, by the transport (plugin_http_test.dart).
  test('a name that resolves to a private address is reached', () async {
    final body = jpegBytes(300);
    up.put('/a', body);
    final r = await fetch('https://lan.example.test/a');
    expect((r as Ok<Uint8List, CoverFetchFailure>).value, body);
  });

  test('a body over 2 MiB is too large', () async {
    up.put('/a', jpegBytes(2 * 1024 * 1024 + 10));
    expect(failureOf(await fetch(url)), CoverFetchFailure.tooLarge);
    expect(await up.settledSockets(), 0);
  });

  test('an HTML body is not an image', () async {
    up.text('/a', '<html><body>sign in</body></html>');
    expect(failureOf(await fetch(url)), CoverFetchFailure.badImage);
  });

  test('404 and 410 are gone, other statuses are temporary', () async {
    up.answer('/a', 404);
    expect(failureOf(await fetch(url)), CoverFetchFailure.gone);
    up.answer('/a', 410);
    expect(failureOf(await fetch(url)), CoverFetchFailure.gone);
    up.answer('/a', 429, {'retry-after': '5'});
    final limited = failureOf(await fetch(url))!;
    expect(limited, CoverFetchFailure.httpStatus);
    expect(limited.definite, isFalse);
    up.answer('/a', 503);
    expect(failureOf(await fetch(url)), CoverFetchFailure.httpStatus);
  });

  test('a body that stops coming is a timeout', () async {
    up.put('/a', jpegBytes(2000));
    up
      ..omitLength = true
      ..stallAfter = 100;
    final r = await fetch(url, limits: HlsUpstream.quick);
    expect(failureOf(r), CoverFetchFailure.timeout);
    expect(await up.settledSockets(), 0);
  });

  test('a cancel is reported as cancelled and closes the socket', () async {
    up.put('/a', jpegBytes());
    final cancel = CancelToken()..cancel();
    expect(
      failureOf(await fetch(url, cancel: cancel)),
      CoverFetchFailure.cancelled,
    );
    expect(await up.settledSockets(), 0);
  });

  test('a body cut short is temporary, not a bad image', () async {
    up.put('/a', jpegBytes(1000));
    up
      ..ignoreRange = true
      ..lieLength = 5000;
    final failure = failureOf(await fetch(url))!;
    expect(failure, CoverFetchFailure.network);
    expect(failure.definite, isFalse);
  });

  test('a spelled :443 is refused before any connection', () async {
    up.put('/a', jpegBytes());
    expect(
      failureOf(await fetch('https://stream.example.test:443/a')),
      CoverFetchFailure.refused,
    );
    expect(up.requests, isEmpty);
  });

  group('signature check', () {
    test('accepts JPEG, PNG and WebP', () {
      expect(
        looksLikeImage(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0])),
        isTrue,
      );
      expect(
        looksLikeImage(
          Uint8List.fromList([
            0x89,
            0x50,
            0x4E,
            0x47,
            0x0D,
            0x0A,
            0x1A,
            0x0A,
            0,
          ]),
        ),
        isTrue,
      );
      expect(
        looksLikeImage(
          Uint8List.fromList([
            0x52,
            0x49,
            0x46,
            0x46,
            1,
            2,
            3,
            4,
            0x57,
            0x45,
            0x42,
            0x50,
          ]),
        ),
        isTrue,
      );
    });

    test('refuses text, GIF, short and empty bodies', () {
      expect(
        looksLikeImage(Uint8List.fromList('GIF89a....'.codeUnits)),
        isFalse,
      );
      expect(looksLikeImage(Uint8List.fromList('<html>'.codeUnits)), isFalse);
      expect(looksLikeImage(Uint8List.fromList([0xFF, 0xD8])), isFalse);
      expect(looksLikeImage(Uint8List(0)), isFalse);
      // A RIFF container that is not WebP (a WAV file).
      expect(
        looksLikeImage(
          Uint8List.fromList([
            0x52,
            0x49,
            0x46,
            0x46,
            1,
            2,
            3,
            4,
            0x57,
            0x41,
            0x56,
            0x45,
          ]),
        ),
        isFalse,
      );
    });
  });
}
