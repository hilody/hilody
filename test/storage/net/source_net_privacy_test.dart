import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/storage/data/net/source_http_client.dart';
import 'package:kanaru/src/storage/data/net/source_net_mapping.dart';
import 'package:kanaru/src/storage/domain/net/source_http_types.dart';
import 'package:kanaru/src/storage/domain/net/source_net_error.dart';
import 'package:logging/logging.dart';

import '../../support/async_settle.dart';
import 'support/result_helpers.dart';
import 'support/source_server.dart';

const _token = 's3cr3t-t0ken-9f2c';

void main() {
  late SourceServer server;
  late SourceHttpClient client;
  late List<LogRecord> logs;
  late StreamSubscription<LogRecord> logSub;
  late Completer<void> hold;

  setUp(() async {
    hold = Completer<void>();
    server = await SourceServer.start();
    client = SourceHttpClient(retryDelay: Duration.zero);
    logs = [];
    Logger.root.level = Level.ALL;
    logSub = Logger.root.onRecord.listen(logs.add);
  });

  tearDown(() async {
    if (!hold.isCompleted) hold.complete();
    await logSub.cancel();
    client.close();
    await server.close();
  });

  /// A request that carries the secret in the path, the query and a header.
  SourceRequest request(Uri base) => SourceRequest(
    url: base.replace(
      path: '/rest/$_token/ping',
      queryParameters: {'u': 'alice', 't': _token},
    ),
    headers: {'authorization': 'Bearer $_token', 'x-token': _token},
  );

  /// Every text an error or a log could show. The host name stands for the
  /// user's server address; the port is part of it.
  void expectNothingLeaked(
    SourceNetError error, {
    List<String> extra = const [],
  }) {
    final texts = [
      error.toString(),
      '${error.kind}',
      for (final r in logs)
        '${r.loggerName} ${r.message} ${r.error} ${r.stackTrace}',
    ];
    for (final needle in [
      _token,
      'alice',
      'Bearer',
      '/rest/',
      '127.0.0.1',
      '${server.port}',
      ...extra,
    ]) {
      for (final text in texts) {
        expect(text, isNot(contains(needle)), reason: 'leaked "$needle"');
      }
    }
  }

  test('a refused connection', () async {
    final port = await closedPort();
    final error = errOf(
      await client.send(request(Uri.parse('http://127.0.0.1:$port'))),
    );
    expect(error.kind, SourceNetErrorKind.unreachable);
    // The client does log the failure, so the checks below look at real text.
    expect(logs.where((r) => r.loggerName == 'SourceHttp'), isNotEmpty);
    expectNothingLeaked(error, extra: ['$port']);
  });

  test('a timeout', () async {
    server.handler = (r, _) => hold.future;
    final error = errOf(
      await client.send(
        request(server.url()),
        deadline: const Duration(milliseconds: 150),
      ),
    );
    expect(error.kind, SourceNetErrorKind.timeout);
    expectNothingLeaked(error);
  });

  test('a refused redirect', () async {
    final other = await SourceServer.start();
    addTearDown(other.close);
    server.handler = (r, _) async {
      r.response
        ..statusCode = 302
        ..headers.set('location', other.url('/$_token').toString());
      await r.response.close();
    };
    final error = errOf(await client.send(request(server.url())));
    expect(error.kind, SourceNetErrorKind.redirectRefused);
    expectNothingLeaked(error, extra: ['${other.port}']);
  });

  test('a rate limit', () async {
    server.handler = (r, _) async {
      r.response
        ..statusCode = 429
        ..headers.set('retry-after', '12');
      await r.response.close();
    };
    final error = errOf(await client.send(request(server.url())));
    expect(error.kind, SourceNetErrorKind.rateLimited);
    expectNothingLeaked(error);
  });

  test('a dropped connection after the retry', () async {
    server.handler = (r, _) => dropConnection(r);
    final error = errOf(await client.send(request(server.url())));
    expectNothingLeaked(error);
  });

  test('a cancel', () async {
    server.handler = (r, _) => hold.future;
    final token = CancelToken();
    final pending = client.send(request(server.url()), cancel: token);
    await until(
      () => server.requests.isNotEmpty,
      what: 'request at the server',
    );
    token.cancel();
    expectNothingLeaked(errOf(await pending));
  });

  test('a body over the limit', () async {
    final small = SourceHttpClient(maxApiBytes: 16);
    addTearDown(small.close);
    server.handler = (r, _) async {
      r.response.write('x' * 100);
      await r.response.close();
    };
    expectNothingLeaked(errOf(await small.send(request(server.url()))));
  });

  group('error text', () {
    test('never holds the address a dart:io exception carried', () {
      final uri = Uri.parse('https://music.secret-host.example:8443/$_token');
      final errors = [
        sourceNetErrorOf(HttpException('Connection closed', uri: uri)),
        sourceNetErrorOf(HttpException('Invalid header', uri: uri)),
        sourceNetErrorOf(
          SocketException(
            'Failed host lookup: music.secret-host.example',
            osError: OSError('Name or service not known', -2),
            address: InternetAddress('10.1.2.3'),
            port: 8443,
          ),
        ),
        sourceNetErrorOf(
          const HandshakeException('music.secret-host.example is not ok'),
        ),
        sourceNetErrorOf(const FormatException('bad $_token')),
        sourceNetErrorOf(TimeoutException('t', const Duration(seconds: 1))),
      ];
      for (final error in errors) {
        expect(error.toString(), isNot(contains('secret-host')));
        expect(error.toString(), isNot(contains(_token)));
        expect(error.toString(), isNot(contains('10.1.2.3')));
        expect(error.toString(), isNot(contains('8443')));
      }
    });

    test('shows only the kind, the status and the wait', () {
      expect(
        const SourceNetError(SourceNetErrorKind.timeout).toString(),
        'SourceNetError(timeout)',
      );
      expect(
        const SourceNetError(
          SourceNetErrorKind.rateLimited,
          statusCode: 429,
          retryAfter: Duration(seconds: 7),
        ).toString(),
        'SourceNetError(rateLimited, status 429, retry after 7s)',
      );
    });
  });
}
