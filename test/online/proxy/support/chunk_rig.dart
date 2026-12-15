import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:kanaru/src/online/data/proxy/upstream_chunk.dart';
import 'package:kanaru/src/online/data/proxy/upstream_fetch.dart';
import 'package:kanaru/src/online/data/proxy/upstream_judge.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/plugins/data/net/plugin_http_stream.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';

import 'proxy_harness.dart';

const chunkTestLimits = ProxyLimits(chunkBytes: 1024, minChunkProgress: 100);

/// A fixture, a pinned client and the stream target for chunk tests. Call
/// [install] once in `main`.
class ChunkRig {
  late ProxyHarness h;
  late UpstreamTarget origin;

  void install() {
    setUp(() async {
      h = await ProxyHarness.start();
      origin = UpstreamTarget(
        Uri.parse('https://stream.example.test/a'),
        const {'x-api-key': 'key-value-1', 'user-agent': 'TestAgent/1'},
      );
    });
    tearDown(() async {
      if (h.fixture.holdHead?.isCompleted == false) {
        h.fixture.holdHead!.complete();
      }
      await h.close();
    });
  }

  Future<UpstreamResult<ChunkResult>> chunk(
    int from,
    int to, {
    UpstreamTarget? start,
    CancelToken? cancel,
    Duration? deadline,
    bool Function()? takeRequest,
    UpstreamSite site = testSite,
  }) => openChunk(
    from,
    to,
    start: start ?? origin,
    origin: origin,
    site: site,
    client: h.client,
    limits: chunkTestLimits,
    cancel: cancel ?? CancelToken(),
    deadline: deadline,
    takeRequest: takeRequest,
  );

  ChunkResult ok(UpstreamResult<ChunkResult> r) =>
      (r as Ok<ChunkResult, RemoteFailure?>).value;

  RemoteFailure fail(UpstreamResult<ChunkResult> r) =>
      (r as Err<ChunkResult, RemoteFailure?>).error!;

  Future<Uint8List> readAll(PluginHttpStreamHandle handle) async {
    final out = BytesBuilder();
    while (true) {
      final read = switch (await handle.read(
        maxBytes: 64 * 1024,
        wait: const Duration(seconds: 2),
      )) {
        Ok(:final value) => value,
        Err() => throw StateError('read failed'),
      };
      if (read.done) return out.takeBytes();
      out.add(read.bytes);
    }
  }
}
