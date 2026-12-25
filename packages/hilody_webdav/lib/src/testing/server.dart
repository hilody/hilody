import 'dart:io';

import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';

import '../webdav_client.dart';

/// [addTearDown] is the test's own: the server is closed after the test.
Future<WebDavClient> serve(
  void Function(Future<void> Function() close) addTearDown,
  Future<void> Function(HttpRequest) handle, {
  int scanSlots = 1,
  Duration idle = const Duration(seconds: 2),
}) async {
  final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  final address =
      (SourceAddress.parse('http://127.0.0.1:${server.port}/dav') as Ok).value
          as SourceAddress;
  final http = SourceHttpClient(limiter: HostLimiter(scanSlots: scanSlots));
  addTearDown(() async {
    http.close();
    await server.close(force: true);
  });
  server.listen(handle);
  return WebDavClient(http, address, 'demo', 'pass', idle: idle);
}

String item(String key, {String extra = '', String etag = 'abc'}) =>
    '<response><href>/dav/$key</href><propstat><prop><resourcetype>${key.isEmpty || key.endsWith('/') ? '<collection/>' : ''}</resourcetype>'
    '${etag.isEmpty ? '' : '<getetag>W/&quot;$etag&quot;</getetag>'}$extra</prop><status>HTTP/1.1 200 OK</status></propstat></response>';

String multi(String items) => '<multistatus xmlns="DAV:">$items</multistatus>';
