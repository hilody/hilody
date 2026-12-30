import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/data/net/fetcher.dart';
import 'package:hilody/src/plugins/data/net/pinned_http.dart';
import 'package:hilody/src/plugins/domain/net/address_rules.dart';
import 'package:hilody/src/plugins/domain/net/fetch_failure.dart';
import 'package:hilody/src/plugins/domain/net/net_policy.dart';

import 'net_test_support.dart';

void main() {
  late TestServer plain;
  late TestServer tls;
  late RecordingDialer dialer;
  late FakeResolver resolver;

  setUp(() async {
    plain = await TestServer.start();
    tls = await TestServer.start(secure: true);
    // Public addresses go to the TLS server, everything else dials as asked.
    dialer = RecordingDialer(
      (a, port) => a.address == fakePublicIp ? tls.port : port,
    );
    resolver = FakeResolver({
      'repo.example.test': [fakePublicIp],
      'mixed.test': [fakePublicIp, '10.0.0.1'],
      'inner.test': ['10.1.2.3'],
    });
  });

  tearDown(() async {
    await plain.close();
    await tls.close();
  });

  HttpFetcher fetcher({
    Duration connect = const Duration(seconds: 5),
    Duration idle = const Duration(seconds: 30),
    Duration total = const Duration(seconds: 10),
    Duration dictionary = const Duration(minutes: 30),
    SocketDialer? dial,
    HostResolver? resolve,
    String userAgent = 'Hilody/test (+https://example.test)',
  }) => HttpFetcher(
    resolver: resolve ?? resolver.call,
    dialer: dial ?? dialer.call,
    context: trustingTestCert(),
    connectLimit: connect,
    idleLimit: idle,
    totalLimit: total,
    dictionaryLimit: dictionary,
    userAgent: userAgent,
  );

  FetchFailure failure(Result<FetchResult, FetchFailure> r) => switch (r) {
    Err(:final error) => error,
    Ok() => fail('expected a failure'),
  };

  FetchResult success(Result<FetchResult, FetchFailure> r) => switch (r) {
    Ok(:final value) => value,
    Err(:final error) => fail('expected success, got $error'),
  };

  Future<void> redirect(HttpRequest r, String location) async {
    r.response.statusCode = 302;
    r.response.headers.set(HttpHeaders.locationHeader, location);
    await r.response.close();
  }

  Future<void> body(HttpRequest r, String text) async {
    r.response.write(text);
    await r.response.close();
  }

  Uri local(String path) => Uri.parse('http://127.0.0.1:${plain.port}$path');
  Uri pub(String path) =>
      Uri.parse('https://repo.example.test:${tls.port}$path');

  test('every request asks for no cached copy', () async {
    String? sent;
    plain.handler = (r) async {
      sent = r.headers.value(HttpHeaders.cacheControlHeader);
      await body(r, 'x');
    };
    success(await fetcher().get(local('/a'), NetPolicy.link));
    expect(sent, 'no-cache');
  });

  group('dictionary', () {
    late File file;
    setUp(() async {
      file = File('${(await Directory.systemTemp.createTemp()).path}/zip');
    });
    tearDown(() => file.parent.delete(recursive: true));
    test(
      'idle resets on bytes, streams to disk beyond total timeout',
      () async {
        expect(NetPolicy.dictionary.maxBytes, 64 * 1024 * 1024);
        expect(NetPolicy.dictionary.fromCatalog, isTrue);
        tls.handler = (r) async {
          r.response.bufferOutput = false;
          for (var i = 0; i < 6; i++) {
            r.response.add([i]);
            await r.response.flush();
            // reuse-ok: test-real-sleep: clock-under-test: each chunk arrives before the idle deadline, but the whole response outlasts it.
            await Future<void>.delayed(const Duration(milliseconds: 80));
          }
          await r.response.close();
        };
        var seen = 0;
        final r = success(
          await fetcher(
            total: const Duration(milliseconds: 30),
            idle: const Duration(milliseconds: 350),
          ).getToFile(
            pub('/zip'),
            file,
            onProgress: (n, _) {
              seen = n;
              expect(file.lengthSync(), n);
            },
          ),
        );
        expect(r.bytes, isEmpty);
        expect(seen, 6);
        expect(await file.readAsBytes(), [0, 1, 2, 3, 4, 5]);
      },
    );
    test('a drip that never idles stops at the total limit', () async {
      expect(dictionaryTotalTimeout, const Duration(minutes: 30));
      var open = true;
      tls.handler = (r) async {
        r.response.bufferOutput = false;
        try {
          while (open) {
            r.response.add([1]);
            await r.response.flush();
            // reuse-ok: test-real-sleep: clock-under-test: bytes keep coming inside the idle limit.
            await Future<void>.delayed(const Duration(milliseconds: 20));
          }
        } on Object {
          // The client hung up.
        }
      };
      final r = await fetcher(dictionary: const Duration(milliseconds: 400))
          .getToFile(pub('/zip'), file)
          .timeout(const Duration(seconds: 3))
          .whenComplete(() => open = false);
      expect(failure(r).kind, FetchFailureKind.timeout);
    });
    for (final reason in [
      FetchFailureKind.cancelled,
      FetchFailureKind.timeout,
      FetchFailureKind.tooLarge,
    ]) {
      test('stalled body: $reason', () async {
        tls.handler = (r) async {
          r.response.bufferOutput = false;
          r.response.write('abc');
          await r.response.flush();
        };
        final token = CancelToken();
        final r = await fetcher(idle: const Duration(milliseconds: 300))
            .getToFile(
              pub('/zip'),
              file,
              cancel: token,
              maxBytes: reason == FetchFailureKind.tooLarge ? 2 : null,
              onProgress: (_, _) {
                if (reason == FetchFailureKind.cancelled) token.cancel();
              },
            )
            .timeout(const Duration(seconds: 3));
        expect(failure(r).kind, reason);
        expect(file.lengthSync(), reason == FetchFailureKind.tooLarge ? 0 : 3);
      });
    }
  });

  group('addresses', () {
    test(
      'a local repository over http is fetched and sends the user agent',
      () async {
        plain.handler = (r) => body(r, '{"ok":true}');
        final r = success(
          await fetcher().get(local('/c.json'), NetPolicy.repo),
        );
        expect(utf8.decode(r.bytes), '{"ok":true}');
        expect(r.kind, AddressKind.local);
        expect(r.finalUrl, local('/c.json'));
        expect(plain.userAgents.single, 'Hilody/test (+https://example.test)');
      },
    );

    test('a public repository connects to the checked address and verifies '
        'the host name over TLS', () async {
      tls.handler = (r) => body(r, 'catalog');
      final r = success(await fetcher().get(pub('/c.json'), NetPolicy.repo));
      expect(utf8.decode(r.bytes), 'catalog');
      expect(r.kind, AddressKind.public);
      expect(dialer.dialed.map((a) => a.address), [fakePublicIp]);
      expect(resolver.lookups, ['repo.example.test']);
    });

    test('an untrusted certificate fails the connection', () async {
      final f = HttpFetcher(resolver: resolver.call, dialer: dialer.call);
      final e = failure(await f.get(pub('/c.json'), NetPolicy.repo));
      expect(e.kind, FetchFailureKind.network);
      expect(tls.requests, isEmpty);
    });

    test(
      'a public name over plain http is refused before any connection',
      () async {
        final e = failure(
          await fetcher().get(
            Uri.parse('http://repo.example.test/c.json'),
            NetPolicy.repo,
          ),
        );
        expect(e.kind, FetchFailureKind.blockedAddress);
        expect(e.reason, AddressProblem.publicNeedsHttps);
        expect(dialer.dialed, isEmpty);
      },
    );

    test('a mixed answer is refused and nothing is dialed', () async {
      final e = failure(
        await fetcher().get(
          Uri.parse('https://mixed.test/c.json'),
          NetPolicy.repo,
        ),
      );
      expect(e.kind, FetchFailureKind.blockedAddress);
      expect(e.reason, AddressProblem.mixedAddresses);
      expect(dialer.dialed, isEmpty);
    });

    test(
      'a public catalog may not point to a name that resolves locally',
      () async {
        final e = failure(
          await fetcher().get(
            Uri.parse('https://inner.test/p.zip'),
            NetPolicy.package,
            catalogKind: AddressKind.public,
          ),
        );
        expect(e.reason, AddressProblem.localFromPublic);
        expect(dialer.dialed, isEmpty);
      },
    );

    test('a package of a local catalog may be local', () async {
      plain.handler = (r) => body(r, 'zip');
      final r = success(
        await fetcher().get(
          local('/p.zip'),
          NetPolicy.package,
          catalogKind: AddressKind.local,
        ),
      );
      expect(utf8.decode(r.bytes), 'zip');
    });

    test('a package without a catalog kind is judged as public', () async {
      final e = failure(
        await fetcher().get(local('/p.zip'), NetPolicy.package),
      );
      expect(e.reason, AddressProblem.localFromPublic);
    });

    test('user info and non-http schemes are refused', () async {
      var e = failure(
        await fetcher().get(
          Uri.parse('https://u:p@repo.example.test/c.json'),
          NetPolicy.repo,
        ),
      );
      expect(e.reason, AddressProblem.userInfo);
      e = failure(
        await fetcher().get(Uri.parse('ftp://x.test/c'), NetPolicy.repo),
      );
      expect(e.kind, FetchFailureKind.invalidUrl);
      expect(dialer.dialed, isEmpty);
    });
  });

  group('redirects', () {
    test('three are followed, the fourth is refused', () async {
      plain.handler = (r) async {
        final n = int.parse(r.uri.pathSegments.last);
        if (n < 3) return redirect(r, '/r/${n + 1}');
        await body(r, 'end');
      };
      final r = success(await fetcher().get(local('/r/0'), NetPolicy.repo));
      expect(r.finalUrl, local('/r/3'));

      plain.handler = (r) async {
        final n = int.parse(r.uri.pathSegments.last);
        await redirect(r, '/r/${n + 1}');
      };
      final e = failure(await fetcher().get(local('/r/0'), NetPolicy.repo));
      expect(e.kind, FetchFailureKind.network);
    });

    test(
      'a redirect from a public origin to the local network is refused',
      () async {
        for (final target in [
          'https://10.0.0.1/x',
          'http://127.0.0.1:${plain.port}/x',
          'https://inner.test/x',
          'https://localhost/x',
          'https://[::1]/x',
        ]) {
          tls.handler = (r) => redirect(r, target);
          final e = failure(
            await fetcher().get(pub('/c.json'), NetPolicy.repo),
          );
          expect(e.kind, FetchFailureKind.blockedAddress, reason: target);
          expect(e.reason, AddressProblem.localFromPublic, reason: target);
        }
        expect(plain.requests, isEmpty);
        expect(dialer.dialed.map((a) => a.address).toSet(), {fakePublicIp});
      },
    );

    test('a redirect from a public origin to plain http is refused', () async {
      tls.handler = (r) => redirect(r, 'http://repo.example.test/x');
      final e = failure(await fetcher().get(pub('/c.json'), NetPolicy.repo));
      expect(e.reason, AddressProblem.publicNeedsHttps);
    });

    test(
      'a local origin that hops through a public host cannot go back',
      () async {
        plain.handler = (r) => redirect(r, pub('/hop').toString());
        tls.handler = (r) => redirect(r, local('/back').toString());
        final e = failure(
          await fetcher().get(local('/c.json'), NetPolicy.repo),
        );
        expect(e.reason, AddressProblem.localFromPublic);
        expect(plain.requests, hasLength(1));
      },
    );

    test('a local origin may redirect to local, and to public https', () async {
      plain.handler = (r) async {
        if (r.uri.path == '/c.json') return redirect(r, '/moved.json');
        await redirect(r, pub('/final').toString());
      };
      tls.handler = (r) => body(r, 'done');
      final r = success(await fetcher().get(local('/c.json'), NetPolicy.repo));
      expect(utf8.decode(r.bytes), 'done');
      expect(r.kind, AddressKind.public);
    });

    test('a redirect without a usable Location fails', () async {
      plain.handler = (r) async {
        r.response.statusCode = 302;
        await r.response.close();
      };
      final e = failure(await fetcher().get(local('/c.json'), NetPolicy.repo));
      expect(e.kind, FetchFailureKind.network);
    });
  });

  group('status', () {
    test('a non-2xx answer is a bad status', () async {
      for (final code in [404, 410, 500]) {
        plain.handler = (r) async {
          r.response.statusCode = code;
          await r.response.close();
        };
        final e = failure(
          await fetcher().get(local('/c.json'), NetPolicy.repo),
        );
        expect(e.kind, FetchFailureKind.badStatus);
        expect(e.status, code);
      }
    });
  });

  group('caps', () {
    test('a body of exactly the cap passes', () async {
      plain.handler = (r) => body(r, 'a' * 1000);
      final r = success(
        await fetcher().get(local('/c'), NetPolicy.repo, maxBytes: 1000),
      );
      expect(r.bytes, hasLength(1000));
    });

    test('a declared length over the cap is refused without reading', () async {
      plain.handler = (r) async {
        r.response.contentLength = 1001;
        r.response.add(List.filled(10, 1));
        await r.response.flush();
        // reuse-ok: test-real-sleep: simulated-latency: the server holds the response for 2 s; the test checks the fetch refuses on the declared length well before (under 1 s)
        await Future<void>.delayed(const Duration(seconds: 2));
      };
      final watch = Stopwatch()..start();
      final e = failure(
        await fetcher().get(local('/c'), NetPolicy.repo, maxBytes: 1000),
      );
      expect(e.kind, FetchFailureKind.tooLarge);
      expect(watch.elapsed, lessThan(const Duration(seconds: 1)));
    });

    test('a streamed body stops one byte past the cap and the rest is not '
        'read', () async {
      var chunksSent = 0;
      plain.handler = (r) async {
        // Chunked: no declared length. 100 chunks of 100 bytes, slowly.
        // Without this the server holds small writes back until 8 KiB.
        r.response.bufferOutput = false;
        var gone = false;
        unawaited(r.response.done.then((_) {}, onError: (_) => gone = true));
        for (var i = 0; i < 100 && !gone; i++) {
          r.response.add(List.filled(100, 7));
          await r.response.flush();
          chunksSent++;
          // reuse-ok: test-real-sleep: simulated-latency: a slow chunked server, so the cut-off has chunks left to stop
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        await r.response.close();
      };
      final e = failure(
        await fetcher().get(local('/c'), NetPolicy.repo, maxBytes: 250),
      );
      expect(e.kind, FetchFailureKind.tooLarge);
      // reuse-ok: test-real-sleep: negative-wait: a snapshot of what the cut-off server had sent 300 ms after the cut: it writes a chunk every 20 ms, 100 in all, so a cut that did not stop it shows far more than 60
      await Future<void>.delayed(const Duration(milliseconds: 300));
      // The server was cut off long before it sent everything.
      expect(chunksSent, lessThan(60));
    });

    test('the policy cap applies when the caller gives none', () async {
      plain.handler = (r) => body(r, 'a' * (64 * 1024 + 1));
      final e = failure(
        await fetcher().get(
          local('/i.png'),
          NetPolicy.icon,
          catalogKind: AddressKind.local,
        ),
      );
      expect(e.kind, FetchFailureKind.tooLarge);
      // A larger override never raises the cap.
      final again = failure(
        await fetcher().get(
          local('/i.png'),
          NetPolicy.icon,
          catalogKind: AddressKind.local,
          maxBytes: 10 * 1024 * 1024,
        ),
      );
      expect(again.kind, FetchFailureKind.tooLarge);
    });
  });

  group('progress', () {
    test('reports bytes and the declared length', () async {
      plain.handler = (r) async {
        r.response.contentLength = 300;
        r.response.add(List.filled(300, 1));
        await r.response.close();
      };
      final seen = <(int, int?)>[];
      success(
        await fetcher().get(
          local('/p.zip'),
          NetPolicy.link,
          onProgress: (got, total) => seen.add((got, total)),
        ),
      );
      expect(seen, isNotEmpty);
      expect(seen.last, (300, 300));
    });

    test('the caller-provided size wins over the declared length', () async {
      plain.handler = (r) => body(r, 'abc');
      final seen = <(int, int?)>[];
      success(
        await fetcher().get(
          local('/p.zip'),
          NetPolicy.link,
          expectedSize: 3,
          onProgress: (got, total) => seen.add((got, total)),
        ),
      );
      expect(seen.last, (3, 3));
    });
  });

  group('time limits and cancel', () {
    /// A raw server that answers with a header and one body byte, then hangs.
    /// [onRequest] runs when the first bytes of a request arrive.
    Future<(ServerSocket, Completer<void>)> stallingServer({
      void Function()? onRequest,
    }) async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close());
      final closed = Completer<void>();
      server.listen((socket) {
        // A client that cancelled before the reply was written resets the
        // connection; that is the test, not an error of the server.
        unawaited(socket.done.then((_) {}, onError: (_) {}));
        socket.listen(
          (_) {
            onRequest?.call();
            socket.write('HTTP/1.1 200 OK\r\ncontent-length: 100\r\n\r\nx');
          },
          onDone: () {
            if (!closed.isCompleted) closed.complete();
          },
          onError: (_) {
            if (!closed.isCompleted) closed.complete();
          },
        );
      });
      return (server, closed);
    }

    test(
      'a slow body ends at the total limit and the socket is closed',
      () async {
        final (server, closed) = await stallingServer();
        final watch = Stopwatch()..start();
        final e = failure(
          await fetcher(total: const Duration(milliseconds: 400)).get(
            Uri.parse('http://127.0.0.1:${server.port}/c.json'),
            NetPolicy.repo,
          ),
        );
        expect(e.kind, FetchFailureKind.timeout);
        expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
        await closed.future.timeout(const Duration(seconds: 5));
      },
    );

    test('a connection that never opens ends at the connect limit and is '
        'cancelled', () async {
      final hanging = HangingDialer();
      final watch = Stopwatch()..start();
      final e = failure(
        await fetcher(
          connect: const Duration(milliseconds: 100),
          dial: hanging.call,
        ).get(pub('/c.json'), NetPolicy.repo),
      );
      expect(e.kind, FetchFailureKind.timeout);
      expect(watch.elapsed, lessThan(const Duration(seconds: 3)));
      expect(hanging.dialed, 1);
      expect(hanging.cancelled, greaterThanOrEqualTo(1));
    });

    test(
      'a lookup that ends after the total limit starts no connection',
      () async {
        final late = Completer<List<InternetAddress>>();
        final hanging = HangingDialer();
        final e = failure(
          await fetcher(
            total: const Duration(milliseconds: 100),
            resolve: (_) => late.future,
            dial: hanging.call,
          ).get(pub('/c.json'), NetPolicy.repo),
        );
        expect(e.kind, FetchFailureKind.timeout);
        late.complete([InternetAddress(fakePublicIp)]);
        // reuse-ok: test-real-sleep: negative-wait: a dial or request after the total timeout would need time to start; nothing positive to wait for
        await Future<void>.delayed(const Duration(milliseconds: 100));
        expect(hanging.dialed, 0);
        expect(tls.requests, isEmpty);
      },
    );

    test('no hop starts after the total limit', () async {
      var hops = 0;
      plain.handler = (r) async {
        hops++;
        // reuse-ok: test-real-sleep: simulated-latency: a hop that takes 150 ms, so the total limit (200 ms) passes during the second hop
        await Future<void>.delayed(const Duration(milliseconds: 150));
        await redirect(r, '/next');
      };
      final e = failure(
        await fetcher(total: const Duration(milliseconds: 200))
            .get(local('/c.json'), NetPolicy.repo),
      );
      expect(e.kind, FetchFailureKind.timeout);
      // reuse-ok: test-real-sleep: negative-wait: a later hop after the 200 ms total limit and the 150 ms hop would need time to start; 400 ms outlasts both
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(hops, lessThanOrEqualTo(2));
      expect(plain.requests.length, hops);
    });

    test('cancel stops a fetch in flight and closes the socket', () async {
      final seen = Completer<void>();
      final (server, closed) = await stallingServer(
        onRequest: () {
          if (!seen.isCompleted) seen.complete();
        },
      );
      final token = CancelToken();
      expect(seen.isCompleted, isFalse);
      final pending = fetcher().get(
        Uri.parse('http://127.0.0.1:${server.port}/c.json'),
        NetPolicy.repo,
        cancel: token,
      );
      await seen.future;
      token.cancel();
      expect(failure(await pending).kind, FetchFailureKind.cancelled);
      await closed.future.timeout(const Duration(seconds: 5));
    });

    test('a token cancelled before the call does no work', () async {
      final token = CancelToken()..cancel();
      final e = failure(
        await fetcher().get(pub('/c.json'), NetPolicy.repo, cancel: token),
      );
      expect(e.kind, FetchFailureKind.cancelled);
      expect(resolver.lookups, isEmpty);
      expect(dialer.dialed, isEmpty);
    });
  });

  group('connection details', () {
    test(
      'a certificate that does not cover the host name is refused',
      () async {
        resolver.answers['other.test'] = [fakePublicIp];
        final e = failure(
          await fetcher().get(
            Uri.parse('https://other.test:${tls.port}/c.json'),
            NetPolicy.repo,
          ),
        );
        expect(e.kind, FetchFailureKind.network);
        expect(tls.requests, isEmpty);
      },
    );

    test(
      'a lookup that uses the whole connect budget is a connect timeout',
      () async {
        final factory = pinnedConnectionFactory(
          check: (_, _) {},
          resolver: (_) async {
            // reuse-ok: test-real-sleep: clock-under-test: the lookup uses 45 of the 50 ms connect budget, which is what is measured
            await Future<void>.delayed(const Duration(milliseconds: 45));
            return [InternetAddress(fakePublicIp)];
          },
          dialer: HangingDialer().call,
          connectTimeout: const Duration(milliseconds: 50),
        );
        final task = await factory(Uri.parse('https://x.test/'), null, null);
        await expectLater(task.socket, throwsA(isA<ConnectTimeout>()));
      },
    );

    test('the connection factory refuses a proxy', () async {
      final factory = pinnedConnectionFactory(check: (_, _) {});
      await expectLater(
        factory(Uri.parse('http://example.test/'), 'proxy', 3128),
        throwsA(isA<SocketException>()),
      );
    });

    test('the next address is tried when the first dial fails', () async {
      resolver.answers['repo.example.test'] = ['93.184.216.35', fakePublicIp];
      final asked = <String>[];
      Future<ConnectionTask<Socket>> dial(InternetAddress a, int port) {
        asked.add(a.address);
        if (a.address == '93.184.216.35') {
          throw const SocketException('refused');
        }
        return dialer.call(a, port);
      }

      tls.handler = (r) => body(r, 'second');
      final r = success(
        await fetcher(dial: dial).get(pub('/c.json'), NetPolicy.repo),
      );
      expect(utf8.decode(r.bytes), 'second');
      expect(asked, ['93.184.216.35', fakePublicIp]);
    });
  });

  group('cancel token', () {
    test(
      'a token shared by many calls keeps no listener after they end',
      () async {
        final token = CancelToken();
        plain.handler = (r) => body(r, 'x');
        for (var i = 0; i < 5; i++) {
          success(
            await fetcher().get(local('/c'), NetPolicy.repo, cancel: token),
          );
          expect(token.listenerCount, 0);
        }
        plain.handler = (r) async {
          r.response.statusCode = 500;
          await r.response.close();
        };
        failure(
          await fetcher().get(local('/c'), NetPolicy.repo, cancel: token),
        );
        expect(token.listenerCount, 0);
        token.cancel();
      },
    );
  });

  test('a refused connection is a network failure, not an exception', () async {
    final closedPort = plain.port;
    await plain.close();
    final e = failure(
      await fetcher().get(
        Uri.parse('http://127.0.0.1:$closedPort/c.json'),
        NetPolicy.repo,
      ),
    );
    expect(e.kind, FetchFailureKind.network);
  });
}
