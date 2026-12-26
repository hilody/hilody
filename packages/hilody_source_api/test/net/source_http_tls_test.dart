import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_source_api/testing.dart';

import 'support/result_helpers.dart';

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
    // Every package beside this one, so that moved source code stays covered.
    final packages = {
      for (final d in Directory('..').listSync().whereType<Directory>())
        if (d.path.startsWith('../hilody_') &&
            File('${d.path}/pubspec.yaml').existsSync())
          d.path.substring('../'.length),
    };
    // This package's own files keep the short path the checks below name.
    final libFiles = [
      for (final name in packages)
        ...Directory(name == 'hilody_source_api' ? 'lib' : '../$name/lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('.dart')),
    ];

    test('lib has files to look at', () {
      expect(libFiles.length, greaterThan(30));
      expect(
        packages,
        containsAll(['hilody_source_api', 'hilody_subsonic', 'hilody_webdav']),
      );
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
          if (f.path != 'lib/src/net/source_http_client.dart' &&
              f.readAsStringSync().contains('onnectionFactory'))
            f.path,
      ];
      expect(offenders, isEmpty);
      final source = File('lib/src/net/source_http_client.dart')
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
                !f.path.startsWith('lib/src/net/'))
              f.path,
        ];
        expect(offenders, isEmpty);
        final inside = libFiles.where(
          (f) =>
              f.path.startsWith('lib/src/net/') &&
              f.readAsStringSync().contains('badCertificateCallback'),
        );
        expect(inside.map((f) => f.path), [
          'lib/src/net/source_http_client.dart',
        ]);
      },
    );
  });
}
