import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/upstream_chunk.dart';
import 'package:kanaru/src/playback/domain/playback_notice.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

import 'support/chunk_rig.dart';

void main() {
  final rig = ChunkRig()..install();
  final (chunk, ok, fail) = (rig.chunk, rig.ok, rig.fail);
  final readAll = rig.readAll;

  test('asks a closed range and opens a valid 206', () async {
    final open = ok(await chunk(0, 1023)) as ChunkOpen;
    expect(rig.h.fixture.requests.single.range, 'bytes=0-1023');
    expect([open.start, open.end, open.total], [0, 1023, 4096]);
    expect(open.target.cached, isTrue);
    expect(await readAll(open.handle), rig.h.fixture.body.sublist(0, 1024));
  });

  test('the last chunk may be short', () async {
    final open = ok(await chunk(4090, 5113)) as ChunkOpen;
    expect([open.start, open.end], [4090, 4095]);
    await open.handle.close();
  });

  test('a redirect is followed and the final URL kept without keys', () async {
    rig.h.fixture.redirect('/a', 'https://cdn.example.test/b');
    final open = ok(await chunk(0, 1023)) as ChunkOpen;
    expect(open.target.url.toString(), 'https://cdn.example.test/b');
    expect(open.target.headers.containsKey('x-api-key'), isFalse);
    await open.handle.close();
  });

  group('refused answers close the handle', () {
    Future<void> expectBadAnswer() async {
      final failure = fail(await chunk(0, 1023));
      expect(failure.code, 'bad-answer');
      expect(await rig.h.settledSockets(), 0);
    }

    test('a 206 that starts elsewhere', () async {
      rig.h.fixture.status(0, 206, {'content-range': 'bytes 5-1000/4096'});
      await expectBadAnswer();
    });

    test('a 206 that ends past the asked end', () async {
      rig.h.fixture.status(0, 206, {'content-range': 'bytes 0-2000/4096'});
      await expectBadAnswer();
    });

    test('a 206 with an unknown total', () async {
      rig.h.fixture.status(0, 206, {'content-range': 'bytes 0-1023/*'});
      await expectBadAnswer();
    });

    test('a 206 without content-range', () async {
      rig.h.fixture.status(0, 206);
      await expectBadAnswer();
    });

    test('a 200 to a ranged request', () async {
      rig.h.fixture.ignoreRange = true;
      expect(fail(await chunk(0, 1023)).code, 'range-ignored');
      expect(await rig.h.settledSockets(), 0);
    });

    test('a gzip body', () async {
      rig.h.fixture.gzip = true;
      await expectBadAnswer();
    });

    test('a 206 below the minimum progress', () async {
      rig.h.fixture.tinyRanges = true;
      await expectBadAnswer();
    });
  });

  test('416 is past the end with the total', () async {
    final past = ok(await chunk(5000, 6023)) as ChunkPastEnd;
    expect(past.total, 4096);
    expect(await rig.h.settledSockets(), 0);
  });

  test('a 416 without a total is a bad answer', () async {
    rig.h.fixture.status(0, 416);
    expect(fail(await chunk(5000, 6023)).code, 'bad-answer');
  });

  group('statuses', () {
    test('403 and 503 are http codes', () async {
      rig.h.fixture.status(0, 403);
      rig.h.fixture.status(1, 503);
      expect(fail(await chunk(0, 1023)).code, 'http-403');
      expect(fail(await chunk(0, 1023)).code, 'http-503');
      expect(await rig.h.settledSockets(), 0);
    });

    test('404 is gone', () async {
      rig.h.fixture.status(0, 404);
      final failure = fail(await chunk(0, 1023));
      expect(failure.code, 'http-404');
      expect(failure.cause, RemoteFailureCause.gone);
    });

    test('429 is rate limited by its retry-after', () async {
      rig.h.fixture.status(0, 429, {'retry-after': '30'});
      final failure = fail(await chunk(0, 1023));
      expect(failure.kind, RemoteFailureKind.rateLimited);
      expect(failure.pauseLength, const Duration(seconds: 30));
    });
  });

  test('a 416 for a range inside the body is a bad answer', () async {
    rig.h.fixture.status(0, 416, {'content-range': 'bytes */4096'});
    expect(fail(await chunk(0, 1023)).code, 'bad-answer');
  });

  test('a bad range is refused before any request', () async {
    expect(fail(await chunk(5, 3)).code, 'bad-answer');
    expect(fail(await chunk(0, 2047)).code, 'bad-answer');
    expect(rig.h.fixture.requests, isEmpty);
  });

  test(
    'a content-length that differs from the range is a bad answer',
    () async {
      rig.h.fixture.status(0, 206, {
        'content-range': 'bytes 0-1023/4096',
        'content-length': '0',
      });
      expect(fail(await chunk(0, 1023)).code, 'bad-answer');
    },
  );

  test('the budget is asked once per upstream request', () async {
    var asked = 0;
    rig.h.fixture.redirect('/a', '/b');
    final open =
        ok(await chunk(0, 1023, takeRequest: () => ++asked > 0)) as ChunkOpen;
    expect(asked, 2);
    await open.handle.close();
  });

  test('a short deadline bounds the whole open', () async {
    rig.h.fixture.holdHead = Completer<void>();
    final result = await chunk(0, 1023, deadline: const Duration(seconds: 1));
    expect(fail(result).code, 'timeout');
  });
}
