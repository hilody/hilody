import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/platform/data/limited_http_body.dart';

void main() {
  for (final declared in [true, false]) {
    test(
      'body limit rejects ${declared ? "declared" : "streamed"} excess before delivery',
      () async {
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final client = HttpClient()..findProxy = (_) => 'DIRECT';
        addTearDown(() async {
          client.close(force: true);
          await server.close(force: true);
        });
        server.listen((request) async {
          final reply = request.response;
          if (declared) reply.contentLength = 4;
          reply.add([1, 2, 3, 4]);
          await reply.close();
        });
        final request = await client.getUrl(
          Uri.parse('http://127.0.0.1:${server.port}/'),
        );
        final error = StateError('over');
        final response = await request.close();
        await expectLater(
          limitedHttpBody(response, 3, error).first,
          throwsA(same(error)),
        );
      },
    );
  }
}
