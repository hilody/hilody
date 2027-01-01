import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/loopback_listener.dart';
import 'package:hilody/src/online/data/proxy/playthroughs.dart';
import 'package:hilody/src/online/data/proxy/plugin_stream_cache.dart';
import 'package:hilody/src/online/data/proxy/proxy_handler.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/platform/domain/network_cost.dart';
import 'package:hilody/src/online/data/proxy/proxy_paths.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/playback/data/remote_open_coordinator.dart';

import '../../support/proxy_rig.dart' show RigAnswer;
import '../../support/proxy_world.dart';
import 'fmp4_builder.dart';
import 'hls_fixtures.dart';
import 'hls_upstream.dart';

/// Limits for HLS serving tests: real pieces, short waits.
const hlsRigLimits = ProxyLimits(
  gateReuse: Duration.zero,
  stall: Duration(seconds: 2),
  demandBudget: Duration(seconds: 5),
  chunkHeadDeadline: Duration(seconds: 5),
);

/// The production time limits (40 s silence deadline, 15 s head and stall),
/// for tests that move a manual clock; only the gate reuse is off.
const hlsManualLimits = ProxyLimits(gateReuse: Duration.zero);

/// 10 s of 44.1 kHz AAC in timescale units.
const segmentTicks = 441000;

/// A valid segment [k] of the fake stream (`tfdt` = the sum of the EXTINF
/// before it). [frames] varies its length.
Uint8List segmentBytes(int k, {int frames = 4, bool strip = false}) =>
    buildSegment(
      tfdt: k * segmentTicks,
      frames: frames,
      styp: !strip,
      sidx: !strip,
    );

/// The world of the proxy tests, wired to an HLS origin instead of the byte
/// fixture, with the real loopback listener and handler in front.
class HlsRig {
  HlsRig._(this.w, this.up);

  final ProxyWorld w;
  final HlsUpstream up;
  late LoopbackListener listener;
  late ProxyHandler handler;
  final client = HttpClient()..autoUncompress = false;

  /// Starts with [segments] valid segments of 10 s behind `/media.m3u8`.
  static Future<HlsRig> start({
    int segments = 4,
    ProxyLimits limits = hlsRigLimits,
    OpenClock clock = const SystemOpenClock(),
    NetworkCost? cost,
    PluginStreamCache? cache,
  }) async {
    final up = await HlsUpstream.start();
    final w = await ProxyWorld.start(limits: limits, clock: clock, cost: cost);
    final rig = HlsRig._(w, up);
    up.text('/media.m3u8', mediaText(segments: segments));
    up.put('/init.mp4', buildInit());
    for (var k = 0; k < segments; k++) {
      up.put('/seg/$k.m4s', segmentBytes(k));
    }
    w.scriptStream(
      url: 'https://stream.example.test/media.m3u8',
      mime: 'application/vnd.apple.mpegurl',
    );
    // Same wiring as the world's, but dialling the HLS origin.
    w.playthroughs.close();
    w.playthroughs = Playthroughs(
      token: w.token,
      installs: w.watcher,
      gate: w.gate,
      runs: StreamingRunClient(w.runner, run: <R>(f) async => f()),
      http: up.client,
      memory: w.memory,
      clock: w.clock,
      limits: limits,
      wake: w.wake,
      cache: cache,
      onCut: (p, offset, failure) =>
          w.cuts.add((url: p.url, offset: offset, failure: failure)),
    );
    rig.handler = ProxyHandler(
      hub: w.playthroughs,
      token: w.token,
      port: () => rig.listener.port,
    );
    rig.listener = LoopbackListener(
      token: w.token,
      limits: limits,
      handler: rig.handler.call,
      onDown: () {},
    );
    await rig.listener.start();
    return rig;
  }

  Uri url({String item = 'song-1'}) => Uri.parse(
    buildProxyUrl(listener.port!, w.token.value, w.installId, w.gen, item),
  );

  /// Opens [item] the way the engine does and returns its proxy URL.
  Future<Uri> opened({String item = 'song-1'}) async {
    final u = url(item: item);
    expect(await w.open(u), isNotNull);
    return u;
  }

  /// A request as mpv sends it, read to its end.
  Future<RigAnswer> get(Uri url, {String? range, String method = 'GET'}) async {
    final request = await client.openUrl(method, url);
    if (range != null) request.headers.set('range', range);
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
    final headers = <String, String>{};
    response.headers.forEach((n, v) => headers[n] = v.first);
    return RigAnswer(response.statusCode, headers, got.takeBytes(), cut: cut);
  }

  /// The upstream paths requested, in order.
  List<String> get paths => [for (final r in up.requests) r.path];

  Future<void> close() async {
    client.close(force: true);
    await listener.close();
    await w.close();
    await up.close();
  }
}

/// The proxy log lines of the `hls timing` steps, text only.
List<String> timingLines(Iterable<String> messages) => [
  for (final m in messages)
    if (m.startsWith('hls timing')) m,
];
