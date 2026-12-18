import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/storage/data/net/host_limiter.dart';
import 'package:hilody/src/storage/data/net/source_exchange.dart';
import 'package:hilody/src/storage/data/net/source_http_client.dart';
import 'package:hilody/src/storage/domain/net/source_address.dart';
import 'package:hilody/src/storage/domain/net/source_http_types.dart';
import 'package:hilody/src/storage/domain/net/source_net_error.dart';
import 'package:hilody/src/storage/domain/net/source_priority.dart';

import 'support/manual_clock.dart';
import '../../support/async_settle.dart';
import 'support/result_helpers.dart';
import 'support/source_server.dart';

void main() {
  late SourceServer server;
  late SourceHttpClient client;
  final hanging = <Completer<void>>[];

  setUp(() async {
    server = await SourceServer.start();
    client = SourceHttpClient(retryDelay: const Duration(milliseconds: 20));
  });

  tearDown(() async {
    for (final c in hanging) {
      if (!c.isCompleted) c.complete();
    }
    hanging.clear();
    client.close();
    await server.close();
  });

  SourceRequest get(String path, {Map<String, String> headers = const {}}) =>
      SourceRequest(url: server.url(path), headers: headers);

  /// Makes the server hold every request open until teardown.
  void hangForever() {
    final c = Completer<void>();
    hanging.add(c);
    server.handler = (request, _) => c.future;
  }

  test(
    'close cancels a queued scan while another client holds the slot',
    () async {
      final limiter = HostLimiter(scanSlots: 1);
      addTearDown(limiter.dispose);
      final limited = SourceHttpClient(limiter: limiter);
      addTearDown(limited.close);
      final url = server.url('/scan');
      final key = sourceHostKey(url);
      final held = await limiter.acquire(key, SourcePriority.scan);
      addTearDown(held.release);
      SourceNetErrorKind? failure;
      final pending = limited
          .send(SourceRequest(url: url, priority: SourcePriority.scan))
          .then((r) => failure = errOf(r).kind);
      await pumpEventQueue();
      expect(failure, isNull);
      limited.close();
      await pumpEventQueue();
      expect(failure, SourceNetErrorKind.cancelled);
      await pending;
      held.release();
      final next = await limiter.acquire(key, SourcePriority.scan);
      next.release();
    },
  );

  group('answers', () {
    test('returns status, headers and body; any status is an answer', () async {
      server.handler = (request, _) async {
        request.response
          ..statusCode = 404
          ..headers.set('x-thing', 'a')
          ..write('missing');
        await request.response.close();
      };
      final response = okOf(await client.send(get('/x')));
      expect(response.status, 404);
      expect(response.headers['x-thing'], 'a');
      expect(utf8.decode(response.body), 'missing');
    });

    test(
      'sends the caller headers and body, and no others of its own',
      () async {
        final bodies = <String>[];
        server.handler = (request, _) async {
          bodies.add(await utf8.decoder.bind(request).join());
          await request.response.close();
        };
        okOf(
          await client.send(
            SourceRequest(
              url: server.url('/dav'),
              method: 'PROPFIND',
              headers: {'authorization': 'Basic abc', 'x-token': 't1'},
              body: Uint8List.fromList(utf8.encode('<xml/>')),
            ),
          ),
        );
        expect(server.requests.single.method, 'PROPFIND');
        expect(server.requests.single.headers['authorization'], 'Basic abc');
        expect(server.requests.single.headers['x-token'], 't1');
        expect(bodies.single, '<xml/>');
      },
    );

    test('decodes a gzip body', () async {
      server.handler = (request, _) async {
        request.response.headers.set('content-encoding', 'gzip');
        request.response.add(gzip.encode(utf8.encode('{"a":1}')));
        await request.response.close();
      };
      expect(utf8.decode(okOf(await client.send(get('/j'))).body), '{"a":1}');
    });

    test(
      'a body over the limit is a protocol error, declared or not',
      () async {
        final small = SourceHttpClient(maxApiBytes: 1024);
        addTearDown(small.close);
        server.handler = (request, n) async {
          if (n == 1) {
            request.response
              ..contentLength = 4096
              ..add(Uint8List(4096));
          } else {
            request.response.headers.chunkedTransferEncoding = true;
            for (var i = 0; i < 8; i++) {
              request.response.add(Uint8List(512));
            }
          }
          await request.response.close();
        };
        for (var i = 0; i < 2; i++) {
          final error = errOf(await small.send(get('/big')));
          expect(error.kind, SourceNetErrorKind.protocol);
        }
      },
    );

    test('a body exactly at the limit is read', () async {
      final small = SourceHttpClient(maxApiBytes: 1024);
      addTearDown(small.close);
      server.handler = (request, _) async {
        request.response.add(Uint8List(1024));
        await request.response.close();
      };
      expect(okOf(await small.send(get('/edge'))).body, hasLength(1024));
    });

    test('the default limit for JSON and XML is 32 MiB', () {
      expect(sourceMaxApiBytes, 32 * 1024 * 1024);
      expect(client.maxApiBytes, 32 * 1024 * 1024);
    });
  });

  group('failures', () {
    test(
      'a closed port is unreachable, and offline when the device is',
      () async {
        final port = await closedPort();
        final request = SourceRequest(
          url: Uri.parse('http://127.0.0.1:$port/'),
        );
        expect(
          errOf(await client.send(request)).kind,
          SourceNetErrorKind.unreachable,
        );

        final offline = SourceHttpClient(isOffline: () => true);
        addTearDown(offline.close);
        expect(
          errOf(await offline.send(request)).kind,
          SourceNetErrorKind.offline,
        );
      },
    );

    test('a name that does not resolve is unreachable', () async {
      final error = errOf(
        await client.send(
          SourceRequest(url: Uri.parse('http://no-such-host.invalid/')),
        ),
      );
      expect(error.kind, SourceNetErrorKind.unreachable);
    });

    test('a server that never answers times out at the deadline', () async {
      hangForever();
      final watch = Stopwatch()..start();
      final error = errOf(
        await client.send(
          get('/'),
          deadline: const Duration(milliseconds: 200),
        ),
      );
      expect(error.kind, SourceNetErrorKind.timeout);
      expect(watch.elapsedMilliseconds, lessThan(3000));
    });

    test('a body that stalls halfway also times out', () async {
      final stall = Completer<void>();
      hanging.add(stall);
      server.handler = (request, _) async {
        request.response.bufferOutput = false;
        request.response.headers.chunkedTransferEncoding = true;
        request.response.add([1, 2, 3]);
        await request.response.flush();
        await stall.future;
      };
      final error = errOf(
        await client.send(
          get('/'),
          deadline: const Duration(milliseconds: 200),
        ),
      );
      expect(error.kind, SourceNetErrorKind.timeout);
    });

    test('cancelling while waiting for the answer ends at once', () async {
      hangForever();
      final token = CancelToken();
      final pending = client.send(get('/'), cancel: token);
      await until(
        () => server.requests.isNotEmpty,
        what: 'request at the server',
      );
      expect(server.requests, hasLength(1));
      token.cancel();
      final error = errOf(await pending.timeout(const Duration(seconds: 2)));
      expect(error.kind, SourceNetErrorKind.cancelled);
      expect(token.listenerCount, 0);
    });

    test('cancelling while the body arrives ends at once', () async {
      final stall = Completer<void>();
      hanging.add(stall);
      server.handler = (request, _) async {
        request.response.bufferOutput = false;
        request.response.headers.chunkedTransferEncoding = true;
        request.response.add([1, 2, 3]);
        await request.response.flush();
        await stall.future;
      };
      final token = CancelToken();
      final pending = client.send(get('/'), cancel: token);
      await until(
        () => server.requests.isNotEmpty,
        what: 'request at the server',
      );
      token.cancel();
      final error = errOf(await pending.timeout(const Duration(seconds: 2)));
      expect(error.kind, SourceNetErrorKind.cancelled);
    });

    test('a token cancelled before the call sends nothing', () async {
      final token = CancelToken()..cancel();
      final error = errOf(await client.send(get('/'), cancel: token));
      expect(error.kind, SourceNetErrorKind.cancelled);
      // reuse-ok: test-real-sleep: negative-wait: nothing may reach the server
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(server.requests, isEmpty);
    });

    test('close fails what is in flight and refuses what comes next', () async {
      hangForever();
      final pending = client.send(get('/'));
      await until(
        () => server.requests.isNotEmpty,
        what: 'request at the server',
      );
      client.close();
      expect(
        errOf(await pending.timeout(const Duration(seconds: 2))).kind,
        SourceNetErrorKind.cancelled,
      );
      expect(
        errOf(await client.send(get('/'))).kind,
        SourceNetErrorKind.cancelled,
      );
      client.close();
    });
  });

  group('retry', () {
    test('a dropped connection is tried once more', () async {
      server.handler = (request, n) async {
        if (n == 1) return dropConnection(request);
        request.response.write('second');
        await request.response.close();
      };
      final response = okOf(await client.send(get('/r')));
      expect(utf8.decode(response.body), 'second');
      expect(server.requests, hasLength(2));
    });

    test(
      'a connection that drops twice is unreachable after two tries',
      () async {
        server.handler = (request, _) => dropConnection(request);
        final error = errOf(await client.send(get('/r')));
        expect(error.kind, SourceNetErrorKind.unreachable);
        expect(server.requests, hasLength(2));
      },
    );

    test('an error status is never retried', () async {
      server.handler = (request, _) async {
        request.response.statusCode = 500;
        await request.response.close();
      };
      expect(okOf(await client.send(get('/e'))).status, 500);
      expect(server.requests, hasLength(1));
    });

    test('a POST is not repeated', () async {
      server.handler = (request, _) => dropConnection(request);
      final error = errOf(
        await client.send(SourceRequest(url: server.url('/p'), method: 'POST')),
      );
      expect(error.kind, SourceNetErrorKind.unreachable);
      expect(server.requests, hasLength(1));
    });

    test('cancelling during the wait before the retry stops it', () async {
      final slow = SourceHttpClient(retryDelay: const Duration(seconds: 5));
      addTearDown(slow.close);
      server.handler = (request, _) => dropConnection(request);
      final token = CancelToken();
      final pending = slow.send(get('/r'), cancel: token);
      await until(
        () => server.requests.isNotEmpty,
        what: 'request at the server',
      );
      token.cancel();
      final error = errOf(await pending.timeout(const Duration(seconds: 2)));
      expect(error.kind, SourceNetErrorKind.cancelled);
      // reuse-ok: test-real-sleep: negative-wait: no retry may reach the server after the cancel
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(server.requests, hasLength(1));
    });
  });

  group('rate limits', () {
    test('429 with Retry-After seconds', () async {
      server.handler = (request, _) async {
        request.response
          ..statusCode = 429
          ..headers.set('retry-after', '7');
        await request.response.close();
      };
      final error = errOf(await client.send(get('/')));
      expect(error.kind, SourceNetErrorKind.rateLimited);
      expect(error.retryAfter, const Duration(seconds: 7));
      expect(error.statusCode, 429);
      expect(server.requests, hasLength(1));
    });

    test('503 with a Retry-After date', () async {
      server.handler = (request, _) async {
        request.response
          ..statusCode = 503
          ..headers.set(
            'retry-after',
            HttpDate.format(DateTime.now().add(const Duration(seconds: 90))),
          );
        await request.response.close();
      };
      final error = errOf(await client.send(get('/')));
      expect(error.kind, SourceNetErrorKind.rateLimited);
      expect(error.retryAfter!.inSeconds, inInclusiveRange(85, 90));
      expect(error.statusCode, 503);
    });

    test('429 without Retry-After has no wait', () async {
      server.handler = (request, _) async {
        request.response.statusCode = 429;
        await request.response.close();
      };
      final error = errOf(await client.send(get('/')));
      expect(error.kind, SourceNetErrorKind.rateLimited);
      expect(error.retryAfter, isNull);
    });

    test(
      'the limiter holds the next request back until the wait is over',
      () async {
        final clock = ManualClock();
        final limiter = HostLimiter(now: () => clock.now, timer: clock.timer);
        addTearDown(limiter.dispose);
        final limited = SourceHttpClient(limiter: limiter);
        addTearDown(limited.close);
        server.handler = (request, n) async {
          if (n == 1) {
            request.response
              ..statusCode = 429
              ..headers.set('retry-after', '30');
          }
          await request.response.close();
        };

        expect(
          errOf(await limited.send(get('/a'))).kind,
          SourceNetErrorKind.rateLimited,
        );
        final next = limited.send(get('/b'));
        // reuse-ok: test-real-sleep: negative-wait: the call must stay queued while the host is paused
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(server.requests, hasLength(1));

        clock.advance(const Duration(seconds: 30));
        expect(okOf(await next).status, 200);
        expect(server.requests, hasLength(2));
      },
    );

    test('a limited client frees its slot when the request fails', () async {
      final limiter = HostLimiter(playbackSlots: 1);
      addTearDown(limiter.dispose);
      final limited = SourceHttpClient(limiter: limiter);
      addTearDown(limited.close);
      server.handler = (request, _) => dropConnection(request);
      for (var i = 0; i < 3; i++) {
        final request = SourceRequest(
          url: server.url('/'),
          method: 'POST',
          priority: SourcePriority.playback,
        );
        expect(
          errOf(await limited.send(request.copy())).kind,
          SourceNetErrorKind.unreachable,
        );
      }
    });
  });

  group('streams', () {
    test('openRange hands over the body with no size limit', () async {
      final small = SourceHttpClient(maxApiBytes: 1024);
      addTearDown(small.close);
      server.handler = (request, _) async {
        request.response
          ..statusCode = 206
          ..headers.set('content-range', 'bytes 0-99999/100000')
          ..add(Uint8List(100000));
        await request.response.close();
      };
      final stream = okOf(
        await small.openRange(get('/a.mp3', headers: {'range': 'bytes=0-'})),
      );
      expect(stream.status, 206);
      expect(stream.headers['content-range'], 'bytes 0-99999/100000');
      final bytes = await stream.body.fold<int>(0, (n, c) => n + c.length);
      expect(bytes, 100000);
      expect(server.requests.single.headers['range'], 'bytes=0-');
    });

    test(
      'the playback slot returns when the body ends or is cancelled',
      () async {
        final limiter = HostLimiter(playbackSlots: 1);
        addTearDown(limiter.dispose);
        final limited = SourceHttpClient(limiter: limiter);
        addTearDown(limited.close);
        server.handler = (request, _) async {
          request.response.bufferOutput = false;
          request.response.headers.chunkedTransferEncoding = true;
          request.response.add([1, 2, 3]);
          await request.response.flush();
          if (request.uri.path == '/short') await request.response.close();
        };
        SourceRequest play(String p) => SourceRequest(
          url: server.url(p),
          priority: SourcePriority.playback,
        );

        final first = okOf(await limited.openRange(play('/short')));
        await first.body.drain<void>();
        final second = okOf(
          await limited
              .openRange(play('/long'))
              .timeout(const Duration(seconds: 2)),
        );
        var chunks = 0;
        final sub = second.body.listen((_) => chunks++);
        await until(() => chunks > 0, what: 'first chunk');
        await sub.cancel();
        final third = okOf(
          await limited
              .openRange(play('/long'))
              .timeout(const Duration(seconds: 2)),
        );
        third.close();
        final fourth = okOf(
          await limited
              .openRange(play('/short'))
              .timeout(const Duration(seconds: 2)),
        );
        await fourth.body.drain<void>();
      },
    );

    test('cancelling the token fails a body being read', () async {
      server.handler = (request, _) async {
        request.response.bufferOutput = false;
        request.response.headers.chunkedTransferEncoding = true;
        request.response.add([1, 2, 3]);
        await request.response.flush();
      };
      final token = CancelToken();
      final stream = okOf(await client.openRange(get('/s'), cancel: token));
      final errors = <Object>[];
      final done = Completer<void>();
      var chunks = 0;
      stream.body.listen(
        (_) => chunks++,
        onError: errors.add,
        onDone: done.complete,
      );
      await until(() => chunks > 0, what: 'first chunk');
      token.cancel();
      await done.future.timeout(const Duration(seconds: 2));
      expect(
        (errors.single as SourceNetError).kind,
        SourceNetErrorKind.cancelled,
      );
    });
  });
}

extension on SourceRequest {
  SourceRequest copy() => SourceRequest(
    url: url,
    method: method,
    headers: headers,
    body: body,
    priority: priority,
  );
}
