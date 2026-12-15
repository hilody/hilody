import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/stream_proxy/body_pump.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:kanaru/src/platform/domain/network_cost.dart';
import 'package:kanaru/src/playback/data/remote_open_coordinator.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

import '../../../support/async_settle.dart';
import 'proxy_world.dart';
import 'sniff_bytes.dart';

/// Small sizes and short times, on the real clock.
const pumpLimits = ProxyLimits(
  chunkBytes: 4096,
  readBytes: 1024,
  markerScan: 1024,
  maxTagBytes: 2048,
  minChunkProgress: 1024,
  stall: Duration(milliseconds: 200),
  headKeep: Duration(milliseconds: 300),
  gateReuse: Duration.zero,
  // Long enough that a loaded machine never reaches it: the failure tests
  // end on the request budget or the record, not on the clock.
  demandBudget: Duration(seconds: 5),
  refreshReserve: Duration(milliseconds: 50),
  reconnectDelay: Duration(milliseconds: 5),
  reconnectDelayCap: Duration(milliseconds: 20),
);

/// [pumpLimits] with a stall that is noticed at once, for the tests that
/// stall the upstream on purpose.
const stallLimits = ProxyLimits(
  chunkBytes: 4096,
  readBytes: 1024,
  markerScan: 1024,
  maxTagBytes: 2048,
  minChunkProgress: 1024,
  stall: Duration(milliseconds: 30),
  headKeep: Duration(milliseconds: 300),
  gateReuse: Duration.zero,
  demandBudget: Duration(seconds: 5),
  refreshReserve: Duration(milliseconds: 50),
  reconnectDelay: Duration(milliseconds: 5),
  reconnectDelayCap: Duration(milliseconds: 20),
);

/// For the tests that run on a `ManualOpenClock`: the clock stands still, so
/// every wait that still uses real time (the chunk head, a read) is far
/// longer than any test, and no backoff is ever needed.
const manualLimits = ProxyLimits(
  chunkBytes: 4096,
  readBytes: 1024,
  markerScan: 1024,
  maxTagBytes: 2048,
  minChunkProgress: 1024,
  stall: Duration(seconds: 15),
  chunkHeadDeadline: Duration(seconds: 15),
  headKeep: Duration(milliseconds: 300),
  gateReuse: Duration.zero,
  demandBudget: Duration(seconds: 40),
  refreshReserve: Duration(milliseconds: 50),
  reconnectDelay: Duration(milliseconds: 5),
  reconnectDelayCap: Duration(milliseconds: 20),
);

/// What a body delivered.
class Drained {
  Drained(this.bytes, {required this.cut});

  final Uint8List bytes;
  final bool cut;
}

/// A world and the helpers that drive a [BodyPump] against it. Call
/// [start] in `setUp` and [close] in `tearDown`.
class PumpHarness {
  late ProxyWorld w;
  late Uint8List body;
  var _started = false;

  Future<void> start({
    ProxyLimits limits = pumpLimits,
    Uint8List? data,
    OpenClock clock = const SystemOpenClock(),
    NetworkCost? cost,
  }) async {
    body = data ?? mp3Stream(10000);
    w = await ProxyWorld.start(
      body: body,
      limits: limits,
      clock: clock,
      cost: cost,
    );
    _started = true;
  }

  /// Closes the world and checks that no upstream socket is left.
  Future<void> close() async {
    if (!_started) return;
    await w.close();
    await until(
      () => w.dialer.openSockets == 0,
      timeout: const Duration(seconds: 2),
      what: 'the upstream sockets to close',
    );
    expect(w.dialer.openSockets, 0, reason: 'an upstream socket is open');
  }

  Future<Uri> opened() async {
    final u = w.url();
    expect(await w.open(u), isNotNull);
    return u;
  }

  BodyPump pumpOf(Uri u, {int from = 0, int? end, void Function()? onClosed}) {
    final p = w.playthroughs.lookup(w.key(u))!;
    return BodyPump(
      w.playthroughs,
      p,
      from: from,
      end: end ?? p.total - 1,
      onClosed: onClosed,
    );
  }

  Future<Drained> drain(BodyPump pump) async {
    final got = BytesBuilder(copy: false);
    var cut = false;
    try {
      await for (final c in pump.stream) {
        got.add(c);
      }
    } on BodyCut {
      cut = true;
    }
    return Drained(got.takeBytes(), cut: cut);
  }

  int headOf(Uri u) => w.playthroughs.lookup(w.key(u))!.headLength;

  List<String?> ranges() => [for (final r in w.fixture.requests) r.range];

  /// The one cut: recorded for [u], the hook called once with [at].
  void expectCut(Uri u, {String? code, RemoteFailureKind? kind, int? at}) {
    final f = w.failureOf(u);
    expect(f, isNotNull);
    if (code != null) expect(f!.code, code);
    if (kind != null) expect(f!.kind, kind);
    expect(w.cuts, hasLength(1));
    expect(w.cuts.single.failure, same(f));
    if (at != null) expect(w.cuts.single.offset, at);
  }
}
