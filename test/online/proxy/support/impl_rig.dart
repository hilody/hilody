import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/online/data/playback/remote_playback_impl.dart';
import 'package:hilody/src/online/data/proxy/plugin_stream_cache.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/playback/data/remote_open_coordinator.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';

import '../../../support/async_settle.dart';
import 'proxy_net.dart';
import 'proxy_world.dart';

/// Small limits with a one second gate reuse (the manual clock keeps an
/// answer fresh until a test advances it).
const implLimits = ProxyLimits(
  chunkBytes: 4096,
  readBytes: 1024,
  markerScan: 1024,
  maxTagBytes: 2048,
  minChunkProgress: 100,
);

/// A rows store whose live list never answers: the first snapshot never
/// arrives.
class SilentRows extends PluginRows {
  SilentRows(super.db);

  @override
  Stream<List<PluginRow>> watchLive() =>
      StreamController<List<PluginRow>>.broadcast().stream;
}

class BindSwitch {
  bool failBind = false;
}

/// The real [OnlineRemotePlayback] on a [ProxyWorld]: the world's database,
/// fake runner and https fixture; the impl builds its own watcher, gate,
/// playthroughs and server. Opening and GETs go through the port as the
/// engine and mpv do.
class ImplRig {
  ImplRig._(this.w, this.port, this.servers, this.binds);

  final ProxyWorld w;
  final OnlineRemotePlayback port;

  /// The servers the impl bound, oldest first.
  final List<HttpServer> servers;

  /// Set `failBind` to make the next binds fail.
  final BindSwitch binds;
  final client = HttpClient()..autoUncompress = false;

  static Future<ImplRig> start({
    Uint8List? body,
    ProxyLimits limits = implLimits,
    OpenClock? clock,
    PluginRows Function(ProxyWorld w)? rows,
    PluginStreamCache? cache,
  }) async {
    final w = await ProxyWorld.start(body: body, limits: limits, clock: clock);
    final servers = <HttpServer>[];
    final binds = BindSwitch();
    final net = proxyTestClient(() => w.fixture.port);
    final port = OnlineRemotePlayback(
      rows: rows?.call(w) ?? w.rows,
      runs: StreamingRunClient(w.runner, run: <R>(f) async => f()),
      http: net.client,
      lockedIds: () async {
        w.lockCalls++;
        final error = w.lockError;
        if (error != null) throw error;
        return w.locked;
      },
      limits: limits,
      clock: w.clock,
      cache: cache,
      bind: (address, p) async {
        if (binds.failBind) throw const SocketException('bind refused');
        final server = await HttpServer.bind(address, p);
        servers.add(server);
        return server;
      },
    );
    return ImplRig._(w, port, servers, binds).._dialer = net.dialer;
  }

  late final SocketTracker _dialer;

  RemoteTrackRef ref({
    String locator = 'song-1',
    String? installId,
    String? account,
    int? durationMs = 180000,
  }) => RemoteTrackRef(
    sourceId: 1,
    installId: installId ?? w.installId,
    account: account,
    locator: locator,
    durationMs: durationMs,
  );

  /// The stream URL of [locator], failing the test when it is not one.
  Future<Uri> url({String locator = 'song-1'}) async {
    final playable = await port.urlFor(ref(locator: locator));
    expect(playable, isA<RemoteStream>());
    return (playable as RemoteStream).uri;
  }

  Future<RemoteOpenOptions?> open(Uri u, [Future<void>? abandoned]) =>
      port.openOptionsFor(u, abandoned: abandoned ?? Completer<void>().future);

  /// A GET as mpv sends it: the status and the body bytes.
  Future<(int, Uint8List)> get(Uri u, {String? range}) async {
    final request = await client.getUrl(u);
    if (range != null) request.headers.set('range', range);
    final response = await request.close();
    final got = BytesBuilder(copy: false);
    await for (final c in response) {
      got.add(c);
    }
    return (response.statusCode, got.takeBytes());
  }

  /// Marks the world's install as locked for the next gate call.
  void lock() => w.locked = {w.installId};

  Future<void> close() async {
    client.close(force: true);
    await port.close();
    await w.close();
    await until(
      () => _dialer.openSockets == 0,
      timeout: const Duration(seconds: 2),
      what: 'the upstream sockets to close',
    );
    expect(_dialer.openSockets, 0, reason: 'an upstream socket is still open');
  }
}
