import 'dart:typed_data';

import '../../../foundation/result.dart';
import '../../../plugins/data/net/plugin_http_stream.dart';
import 'install_view.dart';
import 'media_sniff.dart';
import 'playthrough.dart';
import 'proxy_limits.dart';
import 'proxy_refusal.dart';
import 'remote_failure_map.dart';
import 'upstream_chunk.dart';

/// Reads the first window of [open] and decides the format. On success [p]
/// holds format, total, target and the sniffed head.
Future<OpenOutcome> sniffPlaythrough(
  Playthrough p,
  InstallView view,
  ChunkOpen open,
  ProxyLimits limits,
  Duration Function() left,
) async {
  OpenFailed refused(ProxyRefusal why) => OpenFailed(
    failureOfRefusal(why, installId: view.installId, sourceName: view.name),
  );
  final builder = BytesBuilder();
  // A tag plus padding and one frame is the most a decision may need.
  final cap = limits.maxTagBytes + 2 * limits.markerScan;
  while (true) {
    final remaining = left();
    if (remaining <= Duration.zero) return refused(ProxyRefusal.timeout);
    final read = await open.handle.read(
      maxBytes: limits.readBytes,
      wait: remaining < limits.stall ? remaining : limits.stall,
    );
    // Our own cancel closes the handle: that is no network failure.
    if (p.token.isCancelled || p.closing) return const OpenFailed(null);
    final PluginStreamRead value;
    switch (read) {
      case Err(:final error):
        return OpenFailed(
          failureOfHttp(
            error,
            installId: view.installId,
            sourceName: view.name,
          ),
        );
      case Ok(value: final v):
        value = v;
    }
    if (value.isIdle) return refused(ProxyRefusal.timeout);
    builder.add(value.bytes);
    final bytes = builder.toBytes();
    // A body that ended early is decided on what it held.
    final decision = sniffMedia(
      bytes,
      total: value.done ? bytes.length : open.total,
      limits: limits,
    );
    switch (decision) {
      case SniffFormat(:final format):
        p.format = format;
        p.total = open.total;
        p.target = open.target;
        p.setHead(bytes);
        return const OpenDone();
      case SniffRefused():
        return refused(ProxyRefusal.formatUnsupported);
      case SniffNeedMore():
        if (value.done || bytes.length > cap) {
          return refused(ProxyRefusal.formatUnsupported);
        }
    }
  }
}
