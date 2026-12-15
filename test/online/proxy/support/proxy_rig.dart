import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/stream_proxy/loopback_listener.dart';
import 'package:kanaru/src/online/data/proxy/proxy_handler.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:kanaru/src/online/data/proxy/proxy_paths.dart';
import 'package:kanaru/src/playback/data/remote_open_coordinator.dart';

import 'proxy_world.dart';

import '../../../support/async_settle.dart';

/// What a client got: a head and the body bytes. [cut] = the connection
/// broke before the body was complete.
class RigAnswer {
  RigAnswer(this.status, this.headers, this.body, {this.cut = false});

  final int status;

  /// Lower-case names, first value.
  final Map<String, String> headers;
  final Uint8List body;
  final bool cut;

  bool hasHeaderStartingWith(String prefix) =>
      headers.keys.any((k) => k.startsWith(prefix));
}

/// The world plus the listener and handler, and a plain `HttpClient` that
/// plays mpv. Opening a URL goes through `w.open(url())`, as the engine does.
class ProxyRig {
  ProxyRig._(this.w);

  final ProxyWorld w;
  late LoopbackListener listener;
  late ProxyHandler handler;
  final client = HttpClient()..autoUncompress = false;

  /// The servers the listener bound, oldest first.
  final servers = <HttpServer>[];
  var downs = 0;
  var _failBinds = 0;

  static Future<ProxyRig> start({
    Uint8List? body,
    ProxyLimits limits = worldLimits,
    OpenClock? clock,
    int failBinds = 0,
  }) async {
    final rig = ProxyRig._(
      await ProxyWorld.start(body: body, limits: limits, clock: clock),
    );
    rig._failBinds = failBinds;
    rig.handler = ProxyHandler(
      hub: rig.w.playthroughs,
      token: rig.w.token,
      port: () => rig.listener.port,
    );
    rig.listener = LoopbackListener(
      token: rig.w.token,
      limits: limits,
      handler: rig.handler.call,
      onDown: () => rig.downs++,
      bind: (address, port) async {
        if (rig._failBinds > 0) {
          rig._failBinds--;
          throw const SocketException('bind refused');
        }
        final server = await HttpServer.bind(address, port);
        rig.servers.add(server);
        return server;
      },
    );
    if (failBinds == 0) await rig.listener.start();
    return rig;
  }

  int get port => listener.port!;

  /// The proxy URL of [item] on the bound port.
  Uri url({String item = 'song-1', int? gen, String? install}) => Uri.parse(
    buildProxyUrl(
      port,
      w.token.value,
      install ?? w.installId,
      gen ?? w.gen,
      item,
    ),
  );

  /// A GET (or [method]) as mpv sends it.
  Future<RigAnswer> get(
    Uri url, {
    String? range,
    String method = 'GET',
    Map<String, String> headers = const {},
  }) async {
    final request = await client.openUrl(method, url);
    if (range != null) request.headers.set('range', range);
    headers.forEach(request.headers.set);
    final response = await request.close();
    final got = BytesBuilder(copy: false);
    var cut = false;
    try {
      await for (final c in response) {
        got.add(c);
      }
    } on Object {
      cut = true;
    }
    final headers0 = <String, String>{};
    response.headers.forEach((n, v) => headers0[n] = v.first);
    return RigAnswer(response.statusCode, headers0, got.takeBytes(), cut: cut);
  }

  /// Sends [text] as it is (so Host, target and headers can be wrong) and
  /// reads until the server closes.
  Future<RigAnswer> rawRequest(String text) async {
    final socket = await Socket.connect(InternetAddress.loopbackIPv4, port);
    // Write errors (a reset) also reach `done`; the read below already
    // reports them as a short or empty answer.
    socket.done.ignore();
    socket.write(text);
    final all = BytesBuilder(copy: false);
    await socket
        .timeout(const Duration(seconds: 3), onTimeout: (s) => s.close())
        .forEach(all.add)
        .then((_) {}, onError: (Object _) {});
    socket.destroy();
    final bytes = all.takeBytes();
    final text0 = latin1.decode(bytes);
    final split = text0.indexOf('\r\n\r\n');
    final headText = split < 0 ? text0 : text0.substring(0, split);
    final lines = headText.split('\r\n');
    final headers = <String, String>{};
    for (final line in lines.skip(1)) {
      final i = line.indexOf(':');
      if (i > 0) {
        headers[line.substring(0, i).toLowerCase()] = line
            .substring(i + 1)
            .trim();
      }
    }
    final status = int.tryParse(
      lines.first.split(' ').elementAtOrNull(1) ?? '',
    );
    return RigAnswer(
      status ?? 0,
      headers,
      split < 0 ? Uint8List(0) : bytes.sublist(split + 4),
    );
  }

  /// `GET target` with the given Host (`null` = none) and extra header lines.
  Future<RigAnswer> raw(
    String target, {
    String? host,
    String method = 'GET',
    List<String> extra = const [],
  }) => rawRequest(
    [
      '$method $target HTTP/1.1',
      ?(host == null ? null : 'Host: $host'),
      ...extra,
      'Connection: close',
      '',
      '',
    ].join('\r\n'),
  );

  Future<void> close() async {
    client.close(force: true);
    await listener.close();
    for (final s in servers) {
      await s.close(force: true);
    }
    await w.close();
    expect(await _settled(), 0, reason: 'an upstream socket is still open');
  }

  Future<int> _settled() async {
    await until(
      () => w.dialer.openSockets == 0,
      timeout: const Duration(seconds: 2),
      interval: const Duration(milliseconds: 20),
      what: 'the upstream sockets to close',
    );
    return w.dialer.openSockets;
  }
}
