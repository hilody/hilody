import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/plugins/data/net/plugin_http.dart';
import 'package:hilody/src/plugins/data/net/tls_roots.dart';
import 'package:hilody/src/plugins/data/run/fetch_handler.dart';
import 'package:hilody/src/plugins/data/run/plugin_limiter.dart';
import 'package:hilody/src/plugins/data/run/run_cancel.dart';
import 'package:hilody/src/plugins/domain/run/plugin_engine.dart';

import 'net_test_support.dart';

const _host = 'repo.example.test';

String _sha256(String pem) => sha256
    .convert(
      base64.decode(
        pem.split('\n').where((l) => !l.startsWith('-----')).join(),
      ),
    )
    .toString();

void main() {
  test('the two added roots are the published DigiCert ones', () {
    expect(
      _sha256(digicertTlsRsa4096RootG5),
      '371a00dc0533b3721a7eeb40e8419e70799d2b0a0f2c1d80693165f7cec4ad75',
    );
    expect(
      _sha256(digicertTlsEccP384RootG5),
      '018e13f0772532cf809bd1b17281867283fc48c6e13be9c69812854a490c1b05',
    );
    // Both parse.
    trustingAlso('$digicertTlsRsa4096RootG5$digicertTlsEccP384RootG5');
  });

  group('against a server with its own root', () {
    late TestServer server;

    setUp(() async {
      server = await TestServer.start(secure: true);
      server.handler = (r) => r.response.close();
    });
    tearDown(() => server.close());

    PluginHttpClient client(SecurityContext? context, {int? port}) =>
        PluginHttpClient(
          resolver: FakeResolver({
            _host: [fakePublicIp],
            'other.example.test': [fakePublicIp],
          }).call,
          dialer: RecordingDialer((_, _) => port ?? server.port).call,
          context: context,
        );

    Future<Result<PluginHttpResponse, PluginHttpFailure>> get(
      PluginHttpClient client, [
      String host = _host,
    ]) => client.send(
      PluginHttpRequest(
        method: 'GET',
        url: Uri.parse('https://$host/'),
        headers: const {},
        body: Uint8List(0),
      ),
      deadline: const Duration(seconds: 5),
    );

    Matcher fails(PluginHttpFailure why) =>
        isA<Err<PluginHttpResponse, PluginHttpFailure>>().having(
          (e) => e.error,
          'error',
          why,
        );

    SecurityContext added() =>
        trustingAlso(File(testCertPath).readAsStringSync());

    test('the added root is trusted', () async {
      expect(await get(client(added())), isA<Ok<Object?, Object?>>());
    });

    test('without it the failure is tls, not network', () async {
      expect(await get(client(null)), fails(PluginHttpFailure.tls));
    });

    test('a wrong host name is still refused', () async {
      expect(
        await get(client(added()), 'other.example.test'),
        fails(PluginHttpFailure.tls),
      );
      expect(server.requests, isEmpty);
    });

    test('a connection dropped during the handshake is network', () async {
      final drop = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(drop.close);
      drop.listen((socket) async {
        await socket.first;
        socket.destroy();
      });
      expect(
        await get(client(added(), port: drop.port)),
        fails(PluginHttpFailure.network),
      );
    });

    test('a script sees network; the run remembers tls', () async {
      final context = JobContext(
        installId: 'p',
        job: 1,
        cancel: RunCancel(),
        manifestHosts: const {_host},
      );
      final answer =
          await HttpPluginFetchHandler(
            http: client(null),
            limiter: PluginLimiter(spacing: Duration.zero),
          ).handle(
            EngineFetchRequest(
              installId: 'p',
              method: 'GET',
              url: 'https://$_host/a',
              headers: const [],
              body: Uint8List(0),
              deadlineMs: 5000,
              maxSends: 10,
            ),
            context,
          );
      expect(answer.outcome, EngineFetchOutcome.network);
      expect(context.tlsFailed, isTrue);
      expect(context.requests.single.host, _host);
    });
  });
}
