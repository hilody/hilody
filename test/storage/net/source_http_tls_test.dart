import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/plugins/data/net/plugin_http.dart';
import 'package:kanaru/src/storage/data/net/source_http_client.dart';
import 'package:kanaru/src/storage/domain/net/source_http_types.dart';

import '../../online/proxy/support/proxy_cert.dart';
import 'support/result_helpers.dart';
import 'support/source_server.dart';

/// A public-looking address for a name that really lives on loopback: the
/// plugin client refuses private addresses, so the test points its resolver
/// at a public one and its dialer at the test server.
final _publicIp = InternetAddress('93.184.216.34');

void main() {
  late SourceServer server;

  setUp(() async {
    server = await SourceServer.start(secure: true);
    server.handler = (request, _) async {
      request.response.write('hello');
      await request.response.close();
    };
  });

  tearDown(() => server.close());

  PluginHttpClient pluginClient({SecurityContext? context}) => PluginHttpClient(
    resolver: (_) async => [_publicIp],
    dialer: (address, port) =>
        Socket.startConnect(InternetAddress.loopbackIPv4, server.port),
    context: context,
  );

  PluginHttpRequest pluginRequest() => PluginHttpRequest(
    method: 'GET',
    url: Uri.parse('https://stream.example.test:${server.port}/'),
    headers: const {},
    body: Uint8List(0),
  );

  test('the source client accepts a self-signed certificate', () async {
    final client = SourceHttpClient();
    addTearDown(client.close);
    final response = okOf(
      await client.send(SourceRequest(url: server.url('/'))),
    );
    expect(response.status, 200);
    expect(String.fromCharCodes(response.body), 'hello');
  });

  test('it accepts a certificate made for another name', () async {
    // The certificate names stream.example.test, localhost and 127.0.0.1;
    // the IPv6 loopback address is none of them.
    final SourceServer v6;
    try {
      v6 = await SourceServer.start(
        secure: true,
        address: InternetAddress.loopbackIPv6,
      );
    } on SocketException {
      markTestSkipped('no IPv6 loopback on this machine');
      return;
    }
    addTearDown(v6.close);
    final client = SourceHttpClient();
    addTearDown(client.close);
    final response = okOf(
      await client.send(SourceRequest(url: v6.url('/', '[::1]'))),
    );
    expect(response.status, 200);
  });

  test('the same server through the plugin client is refused', () async {
    final strict = await pluginClient().send(
      pluginRequest(),
      deadline: const Duration(seconds: 5),
    );
    expect(strict, isA<Err<PluginHttpResponse, PluginHttpFailure>>());
    expect(
      (strict as Err<PluginHttpResponse, PluginHttpFailure>).error,
      PluginHttpFailure.network,
    );
    expect(server.requests, isEmpty, reason: 'the handshake must fail');
  });

  test(
    'that refusal is about the certificate: trusting it lets the plugin in',
    () async {
      final trusting = await pluginClient(context: proxyTrustContext())
          .send(pluginRequest(), deadline: const Duration(seconds: 5));
      expect(trusting, isA<Ok<PluginHttpResponse, PluginHttpFailure>>());
      expect(server.requests, hasLength(1));
    },
  );

  test(
    'accepting every certificate does not leak to a later plain client',
    () async {
      final client = SourceHttpClient();
      addTearDown(client.close);
      okOf(await client.send(SourceRequest(url: server.url('/'))));

      // A default dart:io client created afterwards still checks certificates.
      final plain = HttpClient();
      addTearDown(() => plain.close(force: true));
      await expectLater(
        plain.getUrl(server.url('/')),
        throwsA(isA<HandshakeException>()),
      );
    },
  );

  group('where the trust lives', () {
    final libFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();

    test('lib has files to look at', () {
      expect(libFiles.length, greaterThan(100));
    });

    test('nothing installs a global HttpOverrides', () {
      final offenders = [
        for (final f in libFiles)
          if (f.readAsStringSync().contains('HttpOverrides.global')) f.path,
      ];
      expect(offenders, isEmpty);
    });

    test('the socket factory hook is set only by the source client', () {
      final offenders = [
        for (final f in libFiles)
          if (f.path.startsWith('lib/src/storage/') &&
              f.path != 'lib/src/storage/data/net/source_http_client.dart' &&
              f.readAsStringSync().contains('onnectionFactory'))
            f.path,
      ];
      expect(offenders, isEmpty);
      final source = File('lib/src/storage/data/net/source_http_client.dart')
          .readAsStringSync();
      expect(
        RegExp(r'@visibleForTesting\s+set connectionFactory').hasMatch(source),
        isTrue,
      );
      expect(RegExp(r'connectionFactory\s*[,:]').hasMatch(source), isFalse);
    });

    test(
      'a bad-certificate callback exists only in the source network folder',
      () {
        final offenders = [
          for (final f in libFiles)
            if (f.readAsStringSync().contains('badCertificateCallback') &&
                !f.path.startsWith('lib/src/storage/data/net/'))
              f.path,
        ];
        expect(offenders, isEmpty);
        final inside = libFiles.where(
          (f) =>
              f.path.startsWith('lib/src/storage/data/net/') &&
              f.readAsStringSync().contains('badCertificateCallback'),
        );
        expect(inside.map((f) => f.path), [
          'lib/src/storage/data/net/source_http_client.dart',
        ]);
      },
    );
  });
}
