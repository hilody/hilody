import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/online/data/proxy/upstream_chunk.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/plugins/domain/net/cancel_token.dart';

import '../../support/async_settle.dart';
import 'support/chunk_rig.dart';

void main() {
  final rig = ChunkRig()..install();
  final (chunk, ok, fail) = (rig.chunk, rig.ok, rig.fail);

  group('cached target', () {
    UpstreamTarget cached([String url = 'https://cdn.example.test/final']) =>
        UpstreamTarget(Uri.parse(url), const {'user-agent': 'x'}, cached: true);

    test('is requested directly', () async {
      final open = ok(await chunk(0, 1023, start: cached())) as ChunkOpen;
      expect(rig.h.fixture.requests.single.path, '/final');
      expect(rig.h.dialer.dialed, hasLength(1));
      await open.handle.close();
    });

    test('is judged again before every chunk', () async {
      final result = await chunk(
        0,
        1023,
        start: cached('https://evil.example.test/final'),
      );
      expect(fail(result).code, 'blocked-host');
      expect(rig.h.fixture.requests, isEmpty);
    });

    test('a 403 re-follows once from the stream URL with its keys', () async {
      rig.h.fixture.status(0, 403);
      final open = ok(await chunk(0, 1023, start: cached())) as ChunkOpen;
      expect(rig.h.fixture.requests.map((r) => r.path), ['/final', '/a']);
      expect(rig.h.fixture.requests[1].headers['x-api-key'], 'key-value-1');
      expect(open.target.url.path, '/a');
      await open.handle.close();
    });

    test('a 410 re-follows once and a second refusal is reported', () async {
      rig.h.fixture.status(0, 410);
      rig.h.fixture.status(1, 403);
      final failure = fail(await chunk(0, 1023, start: cached()));
      expect(failure.code, 'http-403');
      expect(rig.h.fixture.requests, hasLength(2));
    });

    test('a 403 on the stream URL itself is not retried', () async {
      rig.h.fixture.status(0, 403);
      expect(fail(await chunk(0, 1023)).code, 'http-403');
      expect(rig.h.fixture.requests, hasLength(1));
    });
  });

  group('cancel', () {
    test('while the head is pending, the socket is dropped', () async {
      rig.h.fixture.holdHead = Completer<void>();
      final cancel = CancelToken();
      final pending = chunk(0, 1023, cancel: cancel);
      await until(
        () => rig.h.fixture.requests.isNotEmpty,
        what: 'the head request to reach the fixture',
      );
      cancel.cancel();
      final result = await pending;
      expect((result as Err<ChunkResult, RemoteFailure?>).error, isNull);
      rig.h.fixture.holdHead!.complete();
      expect(await rig.h.settledSockets(), 0);
      expect(rig.h.fixture.requests, hasLength(1));
    });

    test('a cancelled token makes no request', () async {
      final cancel = CancelToken()..cancel();
      await chunk(0, 1023, cancel: cancel);
      expect(rig.h.fixture.requests, isEmpty);
    });
  });

  test('a re-follow shares the budget and the deadline', () async {
    var asked = 0;
    rig.h.fixture.status(0, 403);
    final cached = UpstreamTarget(
      Uri.parse('https://cdn.example.test/final'),
      const {},
      cached: true,
    );
    final open = ok(
      await chunk(0, 1023, start: cached, takeRequest: () => ++asked > 0),
    ) as ChunkOpen;
    expect(asked, 2);
    await open.handle.close();

    // A deadline that is spent by the first try leaves nothing to re-follow.
    rig.h.fixture
      ..status(2, 403)
      ..holdHead = null;
    final spent = await chunk(0, 1023, start: cached, deadline: Duration.zero);
    expect(fail(spent).code, 'timeout');
  });
}
