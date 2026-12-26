import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/data/net/fetcher.dart' show defaultUserAgent;
import 'package:hilody/src/plugins/data/net/plugin_http.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/plugins/domain/net/plugin_fetch_rules.dart';

import '../../support/async_settle.dart';
import 'net_test_support.dart';

void main() {
  late TestServer tls;
  late RecordingDialer dialer;
  late FakeResolver resolver;

  setUp(() async {
    tls = await TestServer.start(secure: true);
    dialer = RecordingDialer((_, _) => tls.port);
    resolver = FakeResolver({
      'repo.example.test': [fakePublicIp],
      'mixed.test': [fakePublicIp, '10.0.0.1'],
      'inner.test': ['10.1.2.3'],
      'loop.test': ['127.0.0.1'],
      'mapped.test': ['::ffff:127.0.0.1'],
      'public.test': [fakePublicIp],
    });
  });

  tearDown(() => tls.close());

  PluginHttpClient client({Duration connect = const Duration(seconds: 5)}) =>
      PluginHttpClient(
        resolver: resolver.call,
        dialer: dialer.call,
        context: trustingTestCert(),
        connectLimit: connect,
      );

  PluginHttpRequest request({
    String method = 'GET',
    String host = 'repo.example.test',
    String path = '/',
    Map<String, String> headers = const {},
    List<int> body = const [],
    String scheme = 'https',
  }) => PluginHttpRequest(
    method: method,
    url: Uri.parse('$scheme://$host:${tls.port}$path'),
    headers: headers,
    body: Uint8List.fromList(body),
  );

  Future<PluginHttpResponse> ok(
    Future<Result<PluginHttpResponse, PluginHttpFailure>> call,
  ) async => switch (await call) {
    Ok(:final value) => value,
    Err(:final error) => fail('expected an answer, got $error'),
  };

  Future<PluginHttpFailure> failed(
    Future<Result<PluginHttpResponse, PluginHttpFailure>> call,
  ) async => switch (await call) {
    Err(:final error) => error,
    Ok() => fail('expected a failure'),
  };

  const deadline = Duration(seconds: 5);

  test('a POST body and the given headers reach the server', () async {
    String? seenBody;
    String? seenType;
    String? seenLength;
    tls.handler = (r) async {
      seenBody = await utf8.decoder.bind(r).join();
      seenType = r.headers.value('content-type');
      seenLength = r.headers.value('content-length');
      r.response.headers.set('x-answer', 'yes');
      r.response.write('pong');
      await r.response.close();
    };
    final answer = await ok(
      client().send(
        request(
          method: 'POST',
          headers: {'content-type': 'application/json', 'x-key': 'abc'},
          body: utf8.encode('{"a":1}'),
        ),
        deadline: deadline,
      ),
    );
    expect(seenBody, '{"a":1}');
    expect(seenType, 'application/json');
    expect(seenLength, '7');
    expect(tls.requests.single.headers.value('x-key'), 'abc');
    expect(answer.status, 200);
    expect(utf8.decode(answer.body), 'pong');
    expect(answer.headers, contains(('x-answer', 'yes')));
  });

  test(
    'the default user agent is sent only when the script set none',
    () async {
      tls.handler = (r) async => r.response.close();
      await ok(client().send(request(), deadline: deadline));
      await ok(
        client().send(
          request(headers: {'user-agent': 'Script/1'}),
          deadline: deadline,
        ),
      );
      expect(tls.userAgents, [defaultUserAgent, 'Script/1']);
    },
  );

  test('a redirect is returned as it is and never followed', () async {
    final target = await TestServer.start(secure: true);
    addTearDown(target.close);
    tls.handler = (r) async {
      r.response.statusCode = 302;
      r.response.headers.set(
        'location',
        'https://repo.example.test:${target.port}/x',
      );
      await r.response.close();
    };
    final answer = await ok(client().send(request(), deadline: deadline));
    expect(answer.status, 302);
    expect(
      answer.headers,
      contains(('location', 'https://repo.example.test:${target.port}/x')),
    );
    expect(tls.requests, hasLength(1));
    expect(target.requests, isEmpty);
  });

  test('429, 503 and 404 are answers with their body', () async {
    for (final status in [429, 503, 404, 500]) {
      tls.handler = (r) async {
        r.response.statusCode = status;
        r.response.headers.set('retry-after', '7');
        r.response.write('body$status');
        await r.response.close();
      };
      final answer = await ok(client().send(request(), deadline: deadline));
      expect(answer.status, status);
      expect(utf8.decode(answer.body), 'body$status');
      expect(answer.headers, contains(('retry-after', '7')));
    }
  });

  test('every Set-Cookie value is kept, names are lower-case', () async {
    tls.handler = (r) async {
      r.response.headers.add('Set-Cookie', 'a=1; Path=/');
      r.response.headers.add('Set-Cookie', 'b=2; Path=/');
      await r.response.close();
    };
    final answer = await ok(client().send(request(), deadline: deadline));
    expect(
      answer.headers.where((h) => h.$1 == 'set-cookie').map((h) => h.$2),
      containsAll(['a=1; Path=/', 'b=2; Path=/']),
    );
  });

  group('body cap', () {
    // 4 MiB over TLS in one process takes seconds on a loaded machine (four
    // copies of the suite at once ran it past the 5 s `deadline` of the other
    // tests). The test is about the cap, not speed, so its deadline is far
    // away; the cap is what ends the exchange.
    const bodyDeadline = Duration(seconds: 25);

    test('exactly 4 MiB arrives', () async {
      tls.handler = (r) async {
        r.response.add(Uint8List(pluginMaxResponseBytes));
        await r.response.close();
      };
      final answer = await ok(client().send(request(), deadline: bodyDeadline));
      expect(answer.body, hasLength(pluginMaxResponseBytes));
    });

    test('one byte more is too large', () async {
      tls.handler = (r) async {
        r.response.add(Uint8List(pluginMaxResponseBytes + 1));
        await r.response.close();
      };
      expect(
        await failed(client().send(request(), deadline: bodyDeadline)),
        PluginHttpFailure.tooLarge,
      );
    });
  });

  group('deadline', () {
    test('a slow answer inside a larger deadline arrives', () async {
      tls.handler = (r) async {
        // reuse-ok: test-real-sleep: simulated-latency: a slow server inside a 4 s deadline
        await Future<void>.delayed(const Duration(milliseconds: 600));
        r.response.write('late');
        await r.response.close();
      };
      final answer = await ok(
        client().send(request(), deadline: const Duration(seconds: 4)),
      );
      expect(utf8.decode(answer.body), 'late');
    });

    test('the timeout is the given deadline and closes the socket', () async {
      final closed = Completer<void>();
      tls.handler = (r) async {
        final socket = await r.response.detachSocket(writeHeaders: false);
        socket.listen((_) {}, onDone: closed.complete, onError: (_) {});
        await closed.future;
      };
      final clock = Stopwatch()..start();
      final failure = await failed(
        client().send(request(), deadline: const Duration(milliseconds: 400)),
      );
      expect(failure, PluginHttpFailure.timeout);
      expect(clock.elapsed, lessThan(const Duration(seconds: 3)));
      await closed.future.timeout(const Duration(seconds: 3));
    });

    test('a hung lookup is a connect timeout', () async {
      final hung = PluginHttpClient(
        resolver: (_) => Completer<List<InternetAddress>>().future,
        dialer: dialer.call,
        context: trustingTestCert(),
        connectLimit: const Duration(milliseconds: 200),
      );
      expect(
        await failed(hung.send(request(), deadline: deadline)),
        PluginHttpFailure.connectTimeout,
      );
    });

    test('a hung dial is a connect timeout', () async {
      final hung = PluginHttpClient(
        resolver: resolver.call,
        dialer: HangingDialer().call,
        context: trustingTestCert(),
        connectLimit: const Duration(milliseconds: 200),
      );
      expect(
        await failed(hung.send(request(), deadline: deadline)),
        PluginHttpFailure.connectTimeout,
      );
    });

    test(
      'a hung dial still reports the send: the dial names the host',
      () async {
        final hung = PluginHttpClient(
          resolver: resolver.call,
          dialer: HangingDialer().call,
          context: trustingTestCert(),
          connectLimit: const Duration(milliseconds: 200),
        );
        var sent = 0;
        expect(
          await failed(
            hung.send(request(), deadline: deadline, onSending: () => sent++),
          ),
          PluginHttpFailure.connectTimeout,
        );
        expect(sent, 1);
      },
    );

    test(
      'an exhausted lookup budget performs zero dials and zero send callbacks',
      () async {
        final exhausted = PluginHttpClient(
          resolver: (_) => Future.value([InternetAddress(fakePublicIp)]),
          dialer: dialer.call,
          context: trustingTestCert(),
          connectLimit: Duration.zero,
        );
        var sent = 0;
        expect(
          await failed(
            exhausted.send(
              request(),
              deadline: deadline,
              onSending: () => sent++,
            ),
          ),
          PluginHttpFailure.connectTimeout,
        );
        expect(dialer.dialed, isEmpty);
        expect(sent, 0);
      },
    );

    test('a deadline inside a hung dial is a connect timeout', () async {
      final hung = PluginHttpClient(
        resolver: resolver.call,
        dialer: HangingDialer().call,
        context: trustingTestCert(),
        connectLimit: const Duration(seconds: 10),
      );
      expect(
        await failed(
          hung.send(request(), deadline: const Duration(milliseconds: 200)),
        ),
        PluginHttpFailure.connectTimeout,
      );
    });

    test('a cancel stops the exchange and closes the socket', () async {
      final closed = Completer<void>();
      final arrived = Completer<void>();
      tls.handler = (r) async {
        final socket = await r.response.detachSocket(writeHeaders: false);
        socket.listen((_) {}, onDone: closed.complete, onError: (_) {});
        arrived.complete();
        await closed.future;
      };
      final cancel = CancelToken();
      final call = client().send(request(), deadline: deadline, cancel: cancel);
      await arrived.future.timeout(const Duration(seconds: 3));
      cancel.cancel();
      expect(await failed(call), PluginHttpFailure.cancelled);
      await closed.future.timeout(const Duration(seconds: 3));
      expect(cancel.listenerCount, 0);
    });

    test('a token already cancelled sends nothing', () async {
      final cancel = CancelToken()..cancel();
      expect(
        await failed(
          client().send(request(), deadline: deadline, cancel: cancel),
        ),
        PluginHttpFailure.cancelled,
      );
      expect(dialer.dialed, isEmpty);
      expect(resolver.lookups, isEmpty);
    });
  });

  group('plain http only to the local network', () {
    for (final host in ['public.test', '8.8.8.8']) {
      test('$host is refused after the lookup and never dialed', () async {
        var sent = 0;
        expect(
          await failed(
            client().send(
              request(host: host, scheme: 'http'),
              deadline: deadline,
              onSending: () => sent++,
            ),
          ),
          PluginHttpFailure.blockedAddress,
        );
        expect(sent, 0);
        expect(dialer.dialed, isEmpty);
      });
    }

    for (final host in [
      'inner.test',
      'loop.test',
      'mixed.test',
      'mapped.test',
      '10.0.0.1',
    ]) {
      test('$host is dialed on its local address only', () async {
        final plain = await TestServer.start();
        addTearDown(plain.close);
        plain.handler = (r) async => r.response.close();
        dialer = RecordingDialer((_, _) => plain.port);
        await ok(
          client().send(
            request(host: host, scheme: 'http'),
            deadline: deadline,
          ),
        );
        expect(dialer.dialed, hasLength(1));
        expect(dialer.dialed.single.address, isNot(fakePublicIp));
      });
    }

    test('a skipped public address does not hide an unreachable one', () async {
      resolver.answers['both.test'] = [
        '192.168.1.2',
        '2606:2800:220:1:248:1893:25c8:1946',
      ];
      final failure = await failed(
        PluginHttpClient(
          resolver: resolver.call,
          dialer: (_, _) =>
              Future.error(SocketException('x', osError: OSError('x', 113))),
        ).send(
          request(host: 'both.test', scheme: 'http'),
          deadline: deadline,
        ),
      );
      expect(failure, PluginHttpFailure.unreachable);
    });

    test('https may reach a private address', () async {
      resolver.answers['repo.example.test'] = ['10.1.2.3'];
      await ok(client().send(request(), deadline: deadline));
      expect(dialer.dialed.single.address, '10.1.2.3');
    });
  });

  group('failures', () {
    test('an unknown name is unreachable (the lookup failed)', () async {
      expect(
        await failed(
          client().send(request(host: 'nowhere.test'), deadline: deadline),
        ),
        PluginHttpFailure.unreachable,
      );
    });

    test('a certificate for another name fails the connection', () async {
      resolver.answers['other.example.test'] = [fakePublicIp];
      expect(
        await failed(
          client().send(
            request(host: 'other.example.test'),
            deadline: deadline,
          ),
        ),
        PluginHttpFailure.network,
      );
      expect(tls.requests, isEmpty);
    });

    test('a socket that connects after a cancel is never used', () async {
      final release = Completer<void>();
      var dialing = false;
      Future<ConnectionTask<Socket>> slowDial(InternetAddress a, int p) async {
        dialing = true;
        await release.future;
        return Socket.startConnect(InternetAddress.loopbackIPv4, tls.port);
      }

      final slow = PluginHttpClient(
        resolver: resolver.call,
        dialer: slowDial,
        context: trustingTestCert(),
      );
      final cancel = CancelToken();
      final call = slow.send(request(), deadline: deadline, cancel: cancel);
      expect(dialing, isFalse);
      await until(() => dialing, what: 'the call reached the dial');
      cancel.cancel();
      release.complete();
      expect(await failed(call), PluginHttpFailure.cancelled);
      // reuse-ok: test-real-sleep: negative-wait: a request on the socket that connected after the cancel would need time to arrive; nothing positive to wait for
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(tls.requests, isEmpty);
    });

    test('an untrusted certificate fails the connection', () async {
      final strict = PluginHttpClient(
        resolver: resolver.call,
        dialer: dialer.call,
        context: SecurityContext(withTrustedRoots: false),
      );
      expect(
        await failed(strict.send(request(), deadline: deadline)),
        PluginHttpFailure.network,
      );
      expect(tls.requests, isEmpty);
    });
  });
  group('no route to any address', () {
    const v6 = '2606:2800:220:1:248:1893:25c8:1946';

    PluginHttpClient scripted(
      Future<ConnectionTask<Socket>> Function(InternetAddress, int) dial, {
      Duration connect = const Duration(seconds: 5),
    }) => PluginHttpClient(
      resolver: FakeResolver({
        'both.test': [fakePublicIp, v6],
      }).call,
      dialer: dial,
      context: trustingTestCert(),
      connectLimit: connect,
    );

    Future<ConnectionTask<Socket>> errno(int code) =>
        Future.error(SocketException('x', osError: OSError('x', code)));

    Future<PluginHttpFailure> run(PluginHttpClient c) =>
        failed(c.send(request(host: 'both.test'), deadline: deadline));

    test('every address with errno 101 is unreachable', () async {
      expect(
        await run(scripted((_, _) => errno(101))),
        PluginHttpFailure.unreachable,
      );
    });

    test('every no-route errno of the platform is unreachable', () async {
      // Linux and Android: 100, 101, 113. iOS and macOS: 50, 51, 65.
      final codes = Platform.isIOS || Platform.isMacOS
          ? [50, 51, 65]
          : [100, 101, 113];
      for (final code in codes) {
        expect(
          await run(scripted((_, _) => errno(code))),
          PluginHttpFailure.unreachable,
          reason: 'errno $code',
        );
      }
    });

    test('an IPv4 timeout then an IPv6 no route stays a timeout', () async {
      final failure = await run(
        scripted((a, _) {
          if (a.type == InternetAddressType.IPv4) {
            return Future.value(
              ConnectionTask.fromSocket(Completer<Socket>().future, () {}),
            );
          }
          return errno(101);
        }, connect: const Duration(milliseconds: 400)),
      );
      expect(failure, PluginHttpFailure.connectTimeout);
    });

    test('a refusal between two no-routes is not unreachable', () async {
      final failure = await run(
        scripted(
          (a, _) => errno(a.type == InternetAddressType.IPv4 ? 111 : 101),
        ),
      );
      expect(failure, PluginHttpFailure.network);
    });
  });
}
