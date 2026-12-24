import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/plugins/data/net/plugin_http.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/testing.dart';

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

  group('where the trust lives in the app', () {
    final libFiles = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'))
        .toList();

    test('the app lib has files to look at', () {
      expect(libFiles.length, greaterThan(100));
    });

    test('nothing in the app installs a global HttpOverrides', () {
      final offenders = [
        for (final f in libFiles)
          if (f.readAsStringSync().contains('HttpOverrides.global')) f.path,
      ];
      expect(offenders, isEmpty);
    });

    test('the app has no bad-certificate callback', () {
      final offenders = [
        for (final f in libFiles)
          if (f.readAsStringSync().contains('badCertificateCallback')) f.path,
      ];
      expect(offenders, isEmpty);
    });

    test('app storage code sets no socket factory hook', () {
      final offenders = [
        for (final f in libFiles)
          if (f.path.startsWith('lib/src/storage/') &&
              f.readAsStringSync().contains('onnectionFactory'))
            f.path,
      ];
      expect(offenders, isEmpty);
    });
  });
}
