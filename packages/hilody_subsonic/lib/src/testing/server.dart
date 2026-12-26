import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';

import '../subsonic_client.dart';
import '../subsonic_provider.dart';

class Server {
  /// [_addTearDown] is the test's `addTearDown`: a started server is closed.
  Server(this._addTearDown);

  final void Function(Future<void> Function() close) _addTearDown;
  final http = SourceHttpClient();
  late SourceAddress address;
  late SubsonicClient client;
  late final provider = SubsonicProvider(client);
  final requests = <HttpRequest>[];
  final params = <Map<String, String>>[];
  Future<void> start(FutureOr<void> Function(HttpRequest request) reply) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _addTearDown(() async {
      http.close();
      await server.close(force: true);
    });
    address =
        (SourceAddress.parse(
              'http://127.0.0.1:${server.port}/music',
            ) as Ok).value
            as SourceAddress;
    client = SubsonicClient.login(http, address, 'A+B', 'päss');
    server.listen((r) async {
      requests.add(r);
      params.add(
        r.method == 'POST'
            ? Uri.splitQueryString(await utf8.decoder.bind(r).join())
            : r.uri.queryParameters,
      );
      await reply(r);
      await r.response.close();
    });
  }
}

void respond(HttpRequest r, {int? code, Map<String, Object?> data = const {}}) {
  r.response.write(
    jsonEncode({
      'subsonic-response': {
        'status': code == null ? 'ok' : 'failed',
        if (code != null) 'error': {'code': code, 'message': 't=server-secret'},
        ...data,
      },
    }),
  );
}
