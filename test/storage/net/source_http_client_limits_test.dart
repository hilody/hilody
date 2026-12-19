import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/storage/data/net/host_limiter.dart';
import 'package:hilody/src/storage/data/net/source_http_client.dart';
import 'package:hilody/src/storage/domain/net/source_address.dart';
import 'package:hilody/src/storage/domain/net/source_http_types.dart';
import 'package:hilody/src/storage/domain/net/source_net_error.dart';
import 'package:hilody/src/storage/domain/net/source_priority.dart';
import 'package:logging/logging.dart';

import '../../support/async_settle.dart';
import 'support/result_helpers.dart';
import 'support/source_server.dart';

/// A connect that never finishes.
Future<ConnectionTask<Socket>> _neverConnects(Uri _, String? _, int? _) async =>
    ConnectionTask.fromSocket(Completer<Socket>().future, () {});

void main() {
  late SourceServer server;
  late HostLimiter limiter;
  final hold = <Completer<void>>[];

  setUp(() async {
    server = await SourceServer.start();
    limiter = HostLimiter(timeoutsBeforeBackoff: 3);
  });

  tearDown(() async {
    for (final c in hold) {
      if (!c.isCompleted) c.complete();
    }
    hold.clear();
    await limiter.dispose();
    await server.close();
  });

  SourceRequest get(String path, {SourcePriority? priority}) => SourceRequest(
    url: server.url(path),
    priority: priority ?? SourcePriority.interactive,
  );

  void hangForever() {
    final c = Completer<void>();
    hold.add(c);
    server.handler = (request, _) => c.future;
  }

  /// Whether the host takes a new request within a moment.
  Future<bool> hostIsOpen() async {
    final key = sourceHostKey(server.url());
    try {
      final permit = await limiter
          .acquire(key, SourcePriority.scan)
          .timeout(const Duration(milliseconds: 150));
      permit.release();
      return true;
    } on TimeoutException {
      return false;
    }
  }

  group('timeouts and the limiter', () {
    test('one deadline timeout counts once', () async {
      final client = SourceHttpClient(limiter: limiter);
      addTearDown(client.close);
      hangForever();
      for (var i = 0; i < 2; i++) {
        final error = errOf(
          await client.send(
            get('/'),
            deadline: const Duration(milliseconds: 100),
          ),
        );
        expect(error.kind, SourceNetErrorKind.timeout);
      }
      expect(await hostIsOpen(), isTrue);

      errOf(
        await client.send(
          get('/'),
          deadline: const Duration(milliseconds: 100),
        ),
      );
      expect(await hostIsOpen(), isFalse);
    });

    test('three consecutive buffered body timeouts after headers trigger host backoff', () async {
      final client = SourceHttpClient(limiter: limiter);
      addTearDown(client.close);
      server.handler = (request, _) async {
        final stall = Completer<void>();
        hold.add(stall);
        request.response.bufferOutput = false;
        request.response.headers.chunkedTransferEncoding = true;
        request.response.add([1, 2, 3]);
        await request.response.flush();
        await stall.future;
      };
      for (var i = 0; i < 2; i++) {
        final error = errOf(
          await client.send(
            get('/stall-$i'),
            deadline: const Duration(milliseconds: 100),
          ),
        );
        expect(error.kind, SourceNetErrorKind.timeout);
      }
      expect(await hostIsOpen(), isTrue);

      final third = errOf(
        await client.send(
          get('/stall-2'),
          deadline: const Duration(milliseconds: 100),
        ),
      );
      expect(third.kind, SourceNetErrorKind.timeout);
      expect(await hostIsOpen(), isFalse);
    });

    test('interactive request returns rateLimited promptly when Retry-After exceeds deadline', () async {
      final client = SourceHttpClient(limiter: limiter);
      addTearDown(client.close);
      server.handler = (request, _) async {
        request.response
          ..statusCode = 503
          ..headers.set('retry-after', '20');
        await request.response.close();
      };

      final first = errOf(await client.send(get('/first')));
      expect(first.kind, SourceNetErrorKind.rateLimited);
      expect(first.statusCode, 503);

      final watch = Stopwatch()..start();
      final second = errOf(
        await client.send(get('/second'), deadline: const Duration(seconds: 9)),
      );
      expect(second.kind, SourceNetErrorKind.rateLimited);
      expect(second.statusCode, 503);
      expect(second.retryAfter, isNotNull);
      expect(watch.elapsedMilliseconds, lessThan(2000));
      expect(server.requests, hasLength(1));
    });

    test('deadline expiring while queued behind a rate limit returns rateLimited instead of timeout', () async {
      final client = SourceHttpClient(limiter: limiter);
      addTearDown(client.close);
      final gate1 = Completer<void>();
      final gate2 = Completer<void>();
      hold.addAll([gate1, gate2]);
      server.handler = (request, n) async {
        if (n == 1) {
          await gate1.future;
          request.response
            ..statusCode = 503
            ..headers.set('retry-after', '20');
          await request.response.close();
          return;
        }
        await gate2.future;
        await request.response.close();
      };

      // Fill both interactive slots before any 503 arrives so /third queues
      // past the pre-acquire check and hits the deadline timer branch.
      final slot1 = client.send(get('/slot-1'));
      final slot2 = client.send(get('/slot-2'));
      await until(() => server.requests.length == 2, what: 'both slots filled');

      final queuedFuture = client.send(
        get('/third'),
        deadline: const Duration(milliseconds: 300),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      gate1.complete();
      expect(errOf(await slot1).kind, SourceNetErrorKind.rateLimited);

      final queued = errOf(await queuedFuture);
      expect(queued.kind, SourceNetErrorKind.rateLimited);
      expect(queued.statusCode, 503);
      expect(queued.retryAfter, isNotNull);
      expect(server.requests, hasLength(2));

      gate2.complete();
      expect(okOf(await slot2).status, 200);
    });

    test('overlapping playback success during 503 pause keeps rateLimited on both early-exit and queued-deadline paths', () async {
      final client = SourceHttpClient(limiter: limiter);
      addTearDown(client.close);
      final gate1 = Completer<void>();
      final gate2 = Completer<void>();
      hold.addAll([gate1, gate2]);
      server.handler = (request, _) async {
        switch (request.uri.path) {
          case '/slot-1':
            await gate1.future;
            request.response
              ..statusCode = 503
              ..headers.set('retry-after', '20');
            await request.response.close();
          case '/slot-2':
            await gate2.future;
            await request.response.close();
          case '/play':
            request.response.statusCode = 200;
            await request.response.close();
          default:
            request.response.statusCode = 200;
            await request.response.close();
        }
      };

      // Fill both interactive slots, queue /queued before the pause, then
      // trigger 503/20s AND a playback 200 during the pause.
      final slot1 = client.send(get('/slot-1'));
      final slot2 = client.send(get('/slot-2'));
      await until(() => server.requests.length == 2, what: 'both slots filled');

      final queuedFuture = client.send(
        get('/queued'),
        deadline: const Duration(milliseconds: 300),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));
      gate1.complete();
      expect(errOf(await slot1).kind, SourceNetErrorKind.rateLimited);

      // Playback bypasses the pause and succeeds while /queued is still waiting.
      expect(
        okOf(await client.send(get('/play', priority: SourcePriority.playback)))
            .status,
        200,
      );

      // Queued-deadline path (207-226) must still report rateLimited, not timeout.
      final queued = errOf(await queuedFuture);
      expect(queued.kind, SourceNetErrorKind.rateLimited);
      expect(queued.statusCode, 503);

      // Early-exit path (241-249) after playback 200 must also report rateLimited promptly.
      final watch = Stopwatch()..start();
      final early = errOf(
        await client.send(
          get('/after-play'),
          deadline: const Duration(milliseconds: 200),
        ),
      );
      expect(early.kind, SourceNetErrorKind.rateLimited);
      expect(early.statusCode, 503);
      expect(watch.elapsedMilliseconds, lessThan(1000));
      expect(
        server.requests.map((r) => r.uri.path),
        unorderedEquals(['/slot-1', '/slot-2', '/play']),
      );

      gate2.complete();
      expect(okOf(await slot2).status, 200);
    });

    test('a connect timeout is a timeout, tried once, and counted', () async {
      var connects = 0;
      final client =
          SourceHttpClient(
              limiter: HostLimiter(timeoutsBeforeBackoff: 1),
              connectTimeout: const Duration(milliseconds: 50),
              retryDelay: const Duration(milliseconds: 20),
            )
            ..connectionFactory = (url, host, port) {
              connects++;
              return _neverConnects(url, host, port);
            };
      addTearDown(client.close);
      final watch = Stopwatch()..start();
      final error = errOf(await client.send(get('/')));
      expect(error.kind, SourceNetErrorKind.timeout);
      expect(connects, 1);
      expect(watch.elapsedMilliseconds, lessThan(1000));
    });

    test('a connect timeout feeds the host backoff', () async {
      final client = SourceHttpClient(
        limiter: limiter,
        connectTimeout: const Duration(milliseconds: 30),
      )..connectionFactory = _neverConnects;
      addTearDown(client.close);
      for (var i = 0; i < 3; i++) {
        expect(
          errOf(await client.send(get('/'))).kind,
          SourceNetErrorKind.timeout,
        );
      }
      expect(await hostIsOpen(), isFalse);
    });

    test('the deadline also covers the wait for a host slot', () async {
      final single = HostLimiter(interactiveSlots: 1);
      addTearDown(single.dispose);
      final client = SourceHttpClient(limiter: single);
      addTearDown(client.close);
      hangForever();
      final first = CancelToken();
      final running = client.send(get('/a'), cancel: first);
      await until(() => server.requests.length == 1, what: 'first request');

      final watch = Stopwatch()..start();
      final queued = errOf(
        await client.send(
          get('/b'),
          deadline: const Duration(milliseconds: 150),
        ),
      );
      expect(queued.kind, SourceNetErrorKind.timeout);
      expect(watch.elapsedMilliseconds, lessThan(2000));

      // The queued call left the queue: the slot goes to the next one.
      server.handler = (request, _) async => request.response.close();
      first.cancel();
      expect(errOf(await running).kind, SourceNetErrorKind.cancelled);
      expect(okOf(await client.send(get('/c'))).status, 200);
      expect(server.requests.map((r) => r.uri.path), ['/a', '/c']);
    });

    test('a scan queued past its deadline waits for a slot and runs', () async {
      final pool = HostLimiter(scanSlots: 4);
      addTearDown(pool.dispose);
      final client = SourceHttpClient(limiter: pool);
      addTearDown(client.close);
      hangForever();
      final tokens = [for (var i = 0; i < 4; i++) CancelToken()];
      final running = [
        for (final t in tokens)
          client.send(
            get('/hang', priority: SourcePriority.scan),
            cancel: t,
            deadline: const Duration(seconds: 5),
          ),
      ];
      await until(
        () => server.requests.length == 4,
        what: 'four scans running',
      );

      final queued = client.send(
        get('/queued', priority: SourcePriority.scan),
        deadline: const Duration(milliseconds: 150),
      );
      // Well past the deadline, still waiting.
      // reuse-ok: test-real-sleep: negative-wait: the queued scan must still be waiting past its 150 ms deadline
      await Future<void>.delayed(const Duration(milliseconds: 400));
      server.handler = (request, _) async => request.response.close();
      tokens.first.cancel();
      expect(okOf(await queued).status, 200);
      for (final t in tokens) {
        t.cancel();
      }
      await Future.wait(running);
    });

    test('a scan opting into deadlineIncludesQueue times out while queued without counting as a host timeout', () async {
      final single = HostLimiter(scanSlots: 1, timeoutsBeforeBackoff: 3);
      addTearDown(single.dispose);
      final client = SourceHttpClient(limiter: single);
      addTearDown(client.close);
      hangForever();
      final first = CancelToken();
      final running = client.send(
        get('/a', priority: SourcePriority.scan),
        cancel: first,
        deadline: const Duration(seconds: 5),
      );
      await until(() => server.requests.length == 1, what: 'first scan');

      for (var i = 0; i < 3; i++) {
        final queued = errOf(
          await client.send(
            get('/queued-$i', priority: SourcePriority.scan),
            deadline: const Duration(milliseconds: 80),
            deadlineIncludesQueue: true,
          ),
        );
        expect(queued.kind, SourceNetErrorKind.timeout);
      }

      // Timed-out queued scans left the queue and never incremented backoff.
      server.handler = (request, _) async => request.response.close();
      first.cancel();
      expect(errOf(await running).kind, SourceNetErrorKind.cancelled);
      expect(
        okOf(
          await client.send(
            get('/after', priority: SourcePriority.scan),
            deadline: const Duration(milliseconds: 500),
            deadlineIncludesQueue: true,
          ),
        ).status,
        200,
      );
      expect(server.requests.map((r) => r.uri.path), ['/a', '/after']);
    });

    test('an interactive request still times out while queued', () async {
      final single = HostLimiter(interactiveSlots: 1);
      addTearDown(single.dispose);
      final client = SourceHttpClient(limiter: single);
      addTearDown(client.close);
      hangForever();
      final first = CancelToken();
      final running = client.send(get('/a'), cancel: first);
      await until(() => server.requests.length == 1, what: 'first request');
      final queued = await client.send(
        get('/b'),
        deadline: const Duration(milliseconds: 150),
      );
      expect(errOf(queued).kind, SourceNetErrorKind.timeout);
      first.cancel();
      await running;
    });

    test(
      'a connect timeout while offline is offline and not counted',
      () async {
        final client = SourceHttpClient(
          limiter: limiter,
          isOffline: () => true,
          connectTimeout: const Duration(milliseconds: 30),
        )..connectionFactory = _neverConnects;
        addTearDown(client.close);
        for (var i = 0; i < 4; i++) {
          expect(
            errOf(await client.send(get('/'))).kind,
            SourceNetErrorKind.offline,
          );
        }
        expect(await hostIsOpen(), isTrue);
      },
    );
  });

  group('body limits', () {
    test('a call can raise or lower the cap for one answer', () async {
      final client = SourceHttpClient(maxApiBytes: 16);
      addTearDown(client.close);
      server.handler = (request, _) async {
        request.response.add(Uint8List(100));
        await request.response.close();
      };
      expect(
        errOf(await client.send(get('/'))).kind,
        SourceNetErrorKind.protocol,
      );
      expect(
        okOf(await client.send(get('/'), maxBytes: 1000)).body,
        hasLength(100),
      );
      expect(
        errOf(await client.send(get('/'), maxBytes: 50)).kind,
        SourceNetErrorKind.protocol,
      );
    });

    test('openStream sends a body with any method and has no cap', () async {
      final client = SourceHttpClient(maxApiBytes: 16);
      addTearDown(client.close);
      String? sent;
      server.handler = (request, _) async {
        sent = await utf8.decoder.bind(request).join();
        request.response.add(Uint8List(5000));
        await request.response.close();
      };
      final response = okOf(
        await client.openStream(
          SourceRequest(
            url: server.url('/dav'),
            method: 'PROPFIND',
            headers: {'depth': 'infinity'},
            body: Uint8List.fromList(utf8.encode('<propfind/>')),
          ),
        ),
      );
      final bytes = await response.body.fold<int>(0, (n, c) => n + c.length);
      expect(bytes, 5000);
      expect(sent, '<propfind/>');
      expect(server.requests.single.method, 'PROPFIND');
    });
  });

  group('compression', () {
    test('audio ranges ask for no compression, API calls keep gzip', () async {
      final client = SourceHttpClient();
      addTearDown(client.close);
      final seen = <String?>[];
      server.handler = (request, _) async {
        seen.add(request.headers.value('accept-encoding'));
        await request.response.close();
      };
      final range = okOf(await client.openRange(get('/a.mp3')));
      await range.body.drain<void>();
      okOf(await client.send(get('/j')));
      final stream = okOf(await client.openStream(get('/p')));
      await stream.body.drain<void>();
      expect(seen[0], 'identity');
      expect(seen[1], contains('gzip'));
      expect(seen[2], contains('gzip'));
    });
  });

  group('repeated headers', () {
    test('two Location headers end as protocol, nothing thrown', () async {
      final client = SourceHttpClient(limiter: limiter);
      addTearDown(client.close);
      server.handler = (request, _) async {
        request.response
          ..statusCode = 302
          ..headers.add('location', '/a')
          ..headers.add('location', '/b');
        await request.response.close();
      };
      expect(
        errOf(await client.send(get('/'))).kind,
        SourceNetErrorKind.protocol,
      );
      expect(await hostIsOpen(), isTrue);
    });

    test('two Retry-After headers are still a rate limit', () async {
      final client = SourceHttpClient();
      addTearDown(client.close);
      server.handler = (request, _) async {
        request.response
          ..statusCode = 429
          ..headers.add('retry-after', '7')
          ..headers.add('retry-after', '9');
        await request.response.close();
      };
      final error = errOf(await client.send(get('/')));
      expect(error.kind, SourceNetErrorKind.rateLimited);
    });
  });

  group('unexpected errors', () {
    test('are logged as a warning with the type only', () async {
      final logs = <LogRecord>[];
      Logger.root.level = Level.ALL;
      final sub = Logger.root.onRecord.listen(logs.add);
      addTearDown(sub.cancel);
      final client = SourceHttpClient()
        ..connectionFactory = (url, host, port) =>
            throw StateError('secret-path-in-text');
      addTearDown(client.close);
      expect(
        errOf(await client.send(get('/'))).kind,
        SourceNetErrorKind.protocol,
      );
      final warnings = logs.where((r) => r.level >= Level.WARNING).toList();
      expect(warnings, hasLength(1));
      expect(warnings.single.message, contains('StateError'));
      for (final r in logs) {
        expect(
          '${r.message} ${r.error} ${r.stackTrace}',
          isNot(contains('secret-path')),
        );
      }
    });
  });
}
