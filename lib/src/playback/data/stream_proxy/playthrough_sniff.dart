import 'dart:typed_data';

import '../../../foundation/result.dart';
import 'media_sniff.dart';
import 'playthrough.dart';
import 'proxy_limits.dart';
import 'proxy_refusal.dart';
import 'upstream_opener.dart';

/// Reads the first window of [open] and decides the format. On success [p]
/// holds format, total, target and the sniffed head.
Future<OpenOutcome> sniffPlaythrough(
  Playthrough p,
  String sourceName,
  ChunkOpen open,
  ProxyLimits limits,
  Duration Function() left,
) async {
  OpenFailed refused(ProxyRefusal why) => OpenFailed(
    failureOfRefusal(why, origin: p.origin, sourceName: sourceName),
  );
  final builder = BytesBuilder();
  // A tag plus the padding or junk after it and three frames is the most a decision may need.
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
    final UpstreamRead value;
    switch (read) {
      case Err(:final error):
        return OpenFailed(error);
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
        p.sequential = !open.handle.rangeHonoured;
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
