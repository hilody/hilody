import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_fetch.dart';
import 'package:hilody/src/online/data/proxy/hls/hls_whole_head.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/online/data/proxy/upstream_judge.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';

import '../support/proxy_harness.dart' show streamOnlySite, testSite;
import 'support/hls_upstream.dart';

void main() {
  late HlsUpstream up;
  setUp(() async => up = await HlsUpstream.start());
  tearDown(() async {
    await up.close();
  });

  Future<WholeResult> fetch(
    String url, {
    int cap = 4096,
    Map<String, String> headers = const {},
    ProxyLimits limits = const ProxyLimits(),
    Duration deadline = const Duration(seconds: 5),
    Duration? headDeadline,
    CancelToken? cancel,
    UpstreamSite site = testSite,
  }) => fetchWhole(
    Uri.parse(url),
    headers,
    originHost: 'stream.example.test',
    site: site,
    client: up.client,
    limits: limits,
    cap: cap,
    deadline: deadline,
    headDeadline: headDeadline,
    cancel: cancel ?? CancelToken(),
  );

  String? codeOf(WholeResult r) =>
      r is WholeFailed ? r.failure?.code : r.runtimeType.toString();

  const url = 'https://stream.example.test/a';
  final data = List.generate(1000, (i) => i & 0xFF);

  test('206 from 0 is read whole', () async {
    up.put('/a', data);
    final r = await fetch(url);
    expect((r as WholeOk).bytes, data);
    expect(r.finalUrl.path, '/a');
    expect(await up.settledSockets(), 0);
  });

  test('206 that starts after 0 is a bad answer', () async {
    up.put('/a', data);
    up.answer('/a', 206, {'content-range': 'bytes 5-9/1000'});
    expect(codeOf(await fetch(url)), 'bad-answer');
  });

  test('a partial 206 is a bad answer, not the whole resource', () async {
    up.put('/a', List.filled(1000, 1));
    up.cutShort = (len: 100, range: 'bytes 0-99/1000');
    expect(codeOf(await fetch(url)), 'bad-answer');
    expect(await up.settledSockets(), 0);
  });

  test('the head rule: a 206 must end at total - 1', () {
    WholeLength head(String range) =>
        expectedWholeLength(206, [('content-range', range)], 4096);
    expect(head('bytes 0-99/1000'), isA<WholeLengthBad>());
    expect(head('bytes 0-999/1000'), isA<WholeLengthKnown>());
  });

  test('206 with a total over the cap is too large', () async {
    up.put('/a', data);
    expect(await fetch(url, cap: 500), isA<WholeTooLarge>());
    expect(await up.settledSockets(), 0);
  });

  test('200 that fits is read whole', () async {
    up.put('/a', data);
    up.ignoreRange = true;
    expect((await fetch(url) as WholeOk).bytes, data);
  });

  test('200 whose content-length is over the cap is refused', () async {
    up.put('/a', data);
    up.ignoreRange = true;
    up.lieLength = 100000;
    expect(await fetch(url), isA<WholeTooLarge>());
    expect(await up.settledSockets(), 0);
  });

  test('chunked 200 growing past the cap is too large', () async {
    up.put('/a', List.filled(2000, 7));
    up
      ..ignoreRange = true
      ..omitLength = true;
    expect(await fetch(url, cap: 500), isA<WholeTooLarge>());
    expect(await up.settledSockets(), 0);
  });

  test('an encoded body is a bad answer', () async {
    up.put('/a', data);
    up.gzip = true;
    expect(codeOf(await fetch(url)), 'bad-answer');
    expect(await up.settledSockets(), 0);
  });

  test('every content-encoding header is read, whatever its case', () async {
    up.put('/a', data);
    up.encodings = ['Identity'];
    expect((await fetch(url) as WholeOk).bytes, data);
    up.encodings = ['identity', 'gzip'];
    expect(codeOf(await fetch(url)), 'bad-answer');
    expect(await up.settledSockets(), 0);
  });

  test('a non-2xx status is reported with its Retry-After', () async {
    up.answer('/a', 429, {'retry-after': '7'});
    final r = await fetch(url) as WholeStatus;
    expect((r.status, r.retryAfter), (429, '7'));
    up.answer('/a', 403);
    expect((await fetch(url) as WholeStatus).status, 403);
    expect(await up.settledSockets(), 0);
  });

  test('a redirect to an undeclared host is followed', () async {
    up.put('/b', data);
    up.answer('/a', 302, {'location': 'https://cdn.example.test/b'});
    final r = await fetch(url, site: streamOnlySite);
    expect((r as WholeOk).finalUrl.host, 'cdn.example.test');
  });

  test('a redirect that leaves https is refused', () async {
    up.answer('/a', 302, {'location': 'http://cdn.example.test/b'});
    expect(codeOf(await fetch(url)), 'redirect-blocked');
  });

  test('a cross-host redirect drops the plugin credentials', () async {
    up.put('/b', data);
    up.answer('/a', 302, {'location': 'https://cdn.example.test/b'});
    const secrets = {'cookie': 'sid=1', 'authorization': 'Bearer x'};
    expect(await fetch(url, headers: secrets), isA<WholeOk>());
    final first = up.requests.firstWhere((r) => r.path == '/a');
    final second = up.requests.firstWhere((r) => r.path == '/b');
    expect(first.headers['cookie'], 'sid=1');
    expect(second.headers.containsKey('cookie'), isFalse);
    expect(second.headers.containsKey('authorization'), isFalse);
  });

  test('a body that stops coming is a timeout', () async {
    up.put('/a', List.filled(2000, 1));
    up
      ..omitLength = true
      ..stallAfter = 100;
    final r = await fetch(url, limits: HlsUpstream.quick);
    expect(codeOf(r), 'timeout');
    expect(await up.settledSockets(), 0);
  });

  test('the whole fetch is bounded by its deadline', () async {
    up.put('/a', data);
    up.holds['/a'] = Completer<void>();
    final r = await fetch(url, deadline: const Duration(milliseconds: 300));
    expect(codeOf(r), 'timeout');
  });

  test('a head that never comes ends after the head deadline', () async {
    up.put('/a', data);
    up.holds['/a'] = Completer<void>();
    final took = Stopwatch()..start();
    final r = await fetch(
      url,
      deadline: const Duration(seconds: 30),
      headDeadline: const Duration(milliseconds: 300),
    );
    expect(codeOf(r), 'timeout');
    expect(took.elapsed, lessThan(const Duration(seconds: 5)));
    expect(await up.settledSockets(), 0);
  });

  test('the head deadline does not cut a body that is coming', () async {
    up.put('/a', List.filled(2000, 1));
    up
      ..omitLength = true
      ..stallAfter = 100;
    final took = Stopwatch()..start();
    final r = await fetch(
      url,
      limits: const ProxyLimits(stall: Duration(milliseconds: 600)),
      headDeadline: const Duration(milliseconds: 150),
    );
    expect(codeOf(r), 'timeout');
    expect(
      took.elapsed,
      greaterThanOrEqualTo(const Duration(milliseconds: 500)),
      reason: 'ended by the stall limit of the body, not by the head limit',
    );
  });

  test('cancel gives a null failure and closes the socket', () async {
    up.put('/a', List.filled(2000, 1));
    up
      ..omitLength = true
      ..stallAfter = 100;
    final cancel = CancelToken();
    // reuse-ok: test-real-sleep: setup: the cancel must land while the body is mid-stream (stalled after 100 bytes); the timer is the trigger, and there is no signal for bytes received
    Future<void>.delayed(const Duration(milliseconds: 150), cancel.cancel);
    final r = await fetch(url, cancel: cancel);
    expect(r, isA<WholeFailed>());
    expect((r as WholeFailed).failure, isNull);
    expect(await up.settledSockets(), 0);
  });

  test('a body cut short of its content-length fails', () async {
    up.put('/a', data);
    up.ignoreRange = true;
    up.lieLength = 2000;
    final r = await fetch(url);
    expect(r, isA<WholeFailed>());
    expect((r as WholeFailed).failure, isNotNull);
    expect(await up.settledSockets(), 0);
  });
}
