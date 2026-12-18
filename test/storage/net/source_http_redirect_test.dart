import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/storage/data/net/source_exchange.dart';
import 'package:hilody/src/storage/data/net/source_http_client.dart';
import 'package:hilody/src/storage/domain/net/source_http_types.dart';
import 'package:hilody/src/storage/domain/net/source_net_error.dart';

import 'support/result_helpers.dart';
import 'support/source_server.dart';

void main() {
  late SourceHttpClient client;
  final servers = <SourceServer>[];

  Future<SourceServer> start({bool secure = false}) async {
    final server = await SourceServer.start(secure: secure);
    servers.add(server);
    return server;
  }

  setUp(() => client = SourceHttpClient());

  tearDown(() async {
    client.close();
    for (final s in servers) {
      await s.close();
    }
    servers.clear();
  });

  ServerHandler redirectTo(String location, {int status = 302}) =>
      (request, _) async {
        request.response
          ..statusCode = status
          ..headers.set('location', location);
        await request.response.close();
      };

  SourceRequest authed(Uri url, {String method = 'GET'}) => SourceRequest(
    url: url,
    method: method,
    headers: {'authorization': 'Bearer secret-token'},
  );

  group('same origin', () {
    test('is followed and keeps the credentials', () async {
      final a = await start();
      a.handler = (request, n) async {
        if (request.uri.path == '/start') {
          request.response
            ..statusCode = 302
            ..headers.set('location', '/next?x=1');
        } else {
          request.response.write('arrived');
        }
        await request.response.close();
      };
      final response = okOf(await client.send(authed(a.url('/start'))));
      expect(response.status, 200);
      expect(String.fromCharCodes(response.body), 'arrived');
      expect(a.requests.map((r) => r.uri.path), ['/start', '/next']);
      expect(a.requests.map((r) => r.headers['authorization']), [
        'Bearer secret-token',
        'Bearer secret-token',
      ]);
    });

    test('a redirect without a Location is handed back as an answer', () async {
      final a = await start();
      a.handler = (request, _) async {
        request.response.statusCode = 302;
        await request.response.close();
      };
      expect(okOf(await client.send(authed(a.url('/')))).status, 302);
    });

    test('303 after a POST becomes a GET without the body', () async {
      final a = await start();
      a.handler = (request, n) async {
        if (n == 1) {
          request.response
            ..statusCode = 303
            ..headers.set('location', '/done');
        }
        await request.response.close();
      };
      okOf(await client.send(authed(a.url('/form'), method: 'POST')));
      expect(a.requests.map((r) => r.method), ['POST', 'GET']);
    });

    test('307 keeps the method', () async {
      final a = await start();
      a.handler = (request, n) async {
        if (n == 1) {
          request.response
            ..statusCode = 307
            ..headers.set('location', '/again');
        }
        await request.response.close();
      };
      okOf(await client.send(authed(a.url('/form'), method: 'PUT')));
      expect(a.requests.map((r) => r.method), ['PUT', 'PUT']);
    });

    test('a loop ends in a protocol error after a few hops', () async {
      final a = await start();
      a.handler = redirectTo('/again');
      final error = errOf(await client.send(authed(a.url('/again'))));
      expect(error.kind, SourceNetErrorKind.protocol);
      expect(a.requests, hasLength(6));
    });
    test('http up to https on default ports (80 to 443) is followed with credentials', () async {
      final plain = await start();
      final secure = await start(secure: true);
      client.connectionFactory = (url, _, _) {
        if (url.isScheme('https')) {
          return Future.value(
            ConnectionTask.fromSocket(
              SecureSocket.connect(
                InternetAddress.loopbackIPv4,
                secure.port,
                onBadCertificate: (_) => true,
              ),
              () {},
            ),
          );
        }
        return Socket.startConnect(InternetAddress.loopbackIPv4, plain.port);
      };
      plain.handler = redirectTo('https://127.0.0.1/secure');
      secure.handler = (request, _) async {
        request.response.write('encrypted');
        await request.response.close();
      };
      final response = okOf(
        await client.send(authed(Uri.parse('http://127.0.0.1/start'))),
      );
      expect(response.status, 200);
      expect(String.fromCharCodes(response.body), 'encrypted');
      expect(plain.requests.map((r) => r.uri.path), ['/start']);
      expect(secure.requests.map((r) => r.uri.path), ['/secure']);
      expect(
        secure.requests.single.headers['authorization'],
        'Bearer secret-token',
      );
    });

    test(
      'http up to https on the same explicit port is followed with credentials',
      () async {
        final plain = await start();
        final secure = await start(secure: true);
        client.connectionFactory = (url, _, _) {
          if (url.isScheme('https')) {
            return Future.value(
              ConnectionTask.fromSocket(
                SecureSocket.connect(
                  InternetAddress.loopbackIPv4,
                  secure.port,
                  onBadCertificate: (_) => true,
                ),
                () {},
              ),
            );
          }
          return Socket.startConnect(InternetAddress.loopbackIPv4, plain.port);
        };
        plain.handler = redirectTo('https://127.0.0.1:8080/secure');
        secure.handler = (request, _) async {
          request.response.write('encrypted');
          await request.response.close();
        };
        final response = okOf(
          await client.send(authed(Uri.parse('http://127.0.0.1:8080/start'))),
        );
        expect(response.status, 200);
        expect(String.fromCharCodes(response.body), 'encrypted');
        expect(plain.requests.map((r) => r.uri.path), ['/start']);
        expect(secure.requests.map((r) => r.uri.path), ['/secure']);
        expect(
          secure.requests.single.headers['authorization'],
          'Bearer secret-token',
        );
      },
    );
  });

  group('other origins are refused', () {
    test('another port: the second server sees nothing', () async {
      final a = await start();
      final b = await start();
      a.handler = redirectTo(b.url('/steal').toString());
      final error = errOf(await client.send(authed(a.url('/'))));
      expect(error.kind, SourceNetErrorKind.redirectRefused);
      expect(error.statusCode, 302);
      expect(a.requests, hasLength(1));
      expect(b.requests, isEmpty);
    });

    test('another host name: the second server sees nothing', () async {
      final a = await start();
      final b = await start();
      a.handler = redirectTo(b.url('/steal', 'localhost').toString());
      final error = errOf(await client.send(authed(a.url('/'))));
      expect(error.kind, SourceNetErrorKind.redirectRefused);
      expect(b.requests, isEmpty);
    });

    test('a target with credentials in it', () async {
      final a = await start();
      a.handler = redirectTo('http://user:pw@127.0.0.1:${a.port}/x');
      expect(
        errOf(await client.send(authed(a.url('/')))).kind,
        SourceNetErrorKind.redirectRefused,
      );
    });

    test('a scheme that is not http or https', () async {
      final a = await start();
      a.handler = redirectTo('ftp://127.0.0.1/x');
      expect(
        errOf(await client.send(authed(a.url('/')))).kind,
        SourceNetErrorKind.redirectRefused,
      );
    });

    test('https down to http, even on the same host', () async {
      final secure = await start(secure: true);
      final plain = await start();
      secure.handler = redirectTo(plain.url('/x').toString());
      final error = errOf(await client.send(authed(secure.url('/'))));
      expect(error.kind, SourceNetErrorKind.redirectRefused);
      expect(plain.requests, isEmpty);
    });
    test('https down to http on default ports is refused', () async {
      final secure = await start(secure: true);
      final plain = await start();
      client.connectionFactory = (url, _, _) {
        if (url.isScheme('https')) {
          return Future.value(
            ConnectionTask.fromSocket(
              SecureSocket.connect(
                InternetAddress.loopbackIPv4,
                secure.port,
                onBadCertificate: (_) => true,
              ),
              () {},
            ),
          );
        }
        return Socket.startConnect(InternetAddress.loopbackIPv4, plain.port);
      };
      secure.handler = redirectTo('http://127.0.0.1/x');
      final error = errOf(
        await client.send(authed(Uri.parse('https://127.0.0.1/'))),
      );
      expect(error.kind, SourceNetErrorKind.redirectRefused);
      expect(plain.requests, isEmpty);
    });

    test(
      'http up to https on another host is refused without sending credentials',
      () async {
        final plain = await start();
        final secure = await start(secure: true);
        client.connectionFactory = (url, _, _) {
          if (url.isScheme('https')) {
            return Future.value(
              ConnectionTask.fromSocket(
                SecureSocket.connect(
                  InternetAddress.loopbackIPv4,
                  secure.port,
                  onBadCertificate: (_) => true,
                ),
                () {},
              ),
            );
          }
          return Socket.startConnect(InternetAddress.loopbackIPv4, plain.port);
        };
        plain.handler = redirectTo('https://localhost/steal');
        final error = errOf(
          await client.send(authed(Uri.parse('http://127.0.0.1/'))),
        );
        expect(error.kind, SourceNetErrorKind.redirectRefused);
        expect(secure.requests, isEmpty);
      },
    );

    test('http up to https on a different port is refused without sending credentials', () async {
      final plain = await start();
      final secure = await start(secure: true);
      plain.handler = redirectTo(secure.url('/secure').toString());
      secure.handler = (request, _) async {
        request.response.write('encrypted');
        await request.response.close();
      };
      final error = errOf(await client.send(authed(plain.url('/'))));
      expect(error.kind, SourceNetErrorKind.redirectRefused);
      expect(error.statusCode, 302);
      expect(plain.requests, hasLength(1));
      expect(secure.requests, isEmpty);
    });

    test('http up to https on a different port 307 redirect is refused without sending POST body', () async {
      final plain = await start();
      final secure = await start(secure: true);
      plain.handler = redirectTo(secure.url('/secure').toString(), status: 307);
      secure.handler = (request, _) async {
        request.response.write('encrypted');
        await request.response.close();
      };
      final error = errOf(
        await client.send(
          SourceRequest(
            url: plain.url('/rest/ping'),
            method: 'POST',
            headers: const {'authorization': 'Bearer secret-token'},
            body: Uint8List.fromList('u=an&p=secret'.codeUnits),
          ),
        ),
      );
      expect(error.kind, SourceNetErrorKind.redirectRefused);
      expect(error.statusCode, 307);
      expect(plain.requests, hasLength(1));
      expect(secure.requests, isEmpty);
    });
  });

  group('isSafeRedirect', () {
    bool safe(String from, String to) =>
        isSafeRedirect(Uri.parse(from), Uri.parse(to));

    test('table', () {
      expect(safe('http://a.example/x', 'http://A.example/y'), isTrue);
      expect(safe('http://a.example:80/x', 'http://a.example/y'), isTrue);
      expect(safe('https://a.example/x', 'https://a.example:443/y'), isTrue);
      expect(safe('http://a.example/x', 'https://a.example/y'), isTrue);
      expect(safe('http://a.example:80/x', 'https://a.example:443/y'), isTrue);
      expect(
        safe('http://a.example:8080/x', 'https://a.example:8080/y'),
        isTrue,
      );
      expect(safe('http://a.example:443/x', 'https://a.example:443/y'), isTrue);
      expect(
        safe('http://a.example:8096/x', 'https://a.example:8920/y'),
        isFalse,
      );
      expect(safe('http://a.example/x', 'https://a.example:8443/y'), isFalse);
      expect(safe('http://a.example:8080/x', 'https://a.example/y'), isFalse);
      expect(safe('http://a.example/x', 'https://b.example/y'), isFalse);
      expect(safe('https://a.example/x', 'http://a.example/y'), isFalse);
      expect(
        safe('https://a.example:8080/x', 'http://a.example:8080/y'),
        isFalse,
      );
      expect(safe('http://a.example/x', 'http://b.example/y'), isFalse);
      expect(safe('http://a.example/x', 'http://a.example:81/y'), isFalse);
      expect(
        safe('http://a.example/x', 'http://a.example.evil.com/y'),
        isFalse,
      );
      expect(safe('http://a.example/x', 'http://u@a.example/y'), isFalse);
      expect(safe('http://a.example/x', 'file:///etc/passwd'), isFalse);
      expect(safe('http://a.example/x', '/relative'), isFalse);
    });
  });
}
