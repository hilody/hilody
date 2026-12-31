import 'dart:async';
import 'dart:typed_data';

import '../../../foundation/result.dart';
import 'media_sniff.dart';
import 'playthrough.dart';
import 'proxy_limits.dart';
import 'proxy_refusal.dart';
import 'upstream_opener.dart';

/// Reads the first window of [open] and decides the format. On success [p]
/// holds format, total, target and the sniffed head.
///
/// A long ID3 tag (a large cover) can run past [open]: the window then goes on
/// with further chunks from [opener]. [open] stays the caller's to close.
Future<OpenOutcome> sniffPlaythrough(
  Playthrough p,
  String sourceName,
  ChunkOpen open,
  UpstreamOpener opener,
  ProxyLimits limits,
  Duration Function() left, {
  Set<String> allowed = pluginSniffFormats,
}) async {
  OpenFailed refused(ProxyRefusal why) => OpenFailed(
    failureOfRefusal(why, origin: p.origin, sourceName: sourceName),
  );
  final builder = BytesBuilder();
  // A decision may need at most a tag, the padding or junk after it and
  // three frames.
  final cap = limits.maxTagBytes + 2 * limits.markerScan;
  // The sniff runs only once the window it asked for is there.
  var wanted = 0;
  final scan = PlaylistScan();
  var chunk = open;
  try {
    while (true) {
      final remaining = left();
      if (remaining <= Duration.zero) return refused(ProxyRefusal.timeout);
      final read = await chunk.handle.read(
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
      final chunkOnly =
          value.done &&
          builder.length == chunk.end + 1 &&
          builder.length < open.total;
      if (builder.length < wanted && !value.done) continue;
      // A chunk that ended short of the window goes on without a sniff.
      if (builder.length >= wanted || !chunkOnly) {
        final bytes = builder.toBytes();
        // A body that ended early is decided on what it held.
        final decision = sniffMedia(
          bytes,
          total: value.done && !chunkOnly ? bytes.length : open.total,
          limits: limits,
          allowed: allowed,
          scan: scan,
        );
        switch (decision) {
          case SniffFormat(:final format):
            final digest = await headDigestOf(bytes);
            if (p.token.isCancelled || p.closing) return const OpenFailed(null);
            p.format = format;
            p.total = open.total;
            p.sequential = !open.handle.rangeHonoured;
            p.target = open.target;
            p.setHead(bytes, digest);
            p.headFromStore = open.fromStore;
            // Only now: a login page in place of the file must not be stored.
            final session = p.cacheSession;
            if (session != null) {
              unawaited(
                session.accept(
                  bytes,
                  total: open.total,
                  format: format,
                  clock: p.clock,
                  answerWithin: limits.openDeadline,
                ),
              );
            }
            return const OpenDone();
          case SniffRefused():
            // A stored start that no longer passes must not be tried again.
            if (open.fromStore) p.cacheSession?.discard();
            return refused(ProxyRefusal.formatUnsupported);
          case SniffNeedMore(:final atLeast):
            if ((value.done && !chunkOnly) || bytes.length > cap) {
              if (open.fromStore) p.cacheSession?.discard();
              return refused(ProxyRefusal.formatUnsupported);
            }
            wanted = atLeast;
        }
        if (!chunkOnly) continue;
      }
      final next = await opener.open(
        open.target,
        builder.length,
        builder.length + limits.chunkBytes - 1,
        cancel: p.token,
        deadline: left(),
      );
      if (p.token.isCancelled || p.closing) {
        if (next case Ok(value: final ChunkOpen o)) await o.handle.close();
        return const OpenFailed(null);
      }
      switch (next) {
        case Err(:final error):
          return OpenFailed(error);
        case Ok(value: final ChunkOpen o):
          if (!identical(chunk, open)) await chunk.handle.close();
          chunk = o;
          if (o.total != open.total) return refused(ProxyRefusal.sizeChanged);
          if (!o.handle.rangeHonoured) return refused(ProxyRefusal.badAnswer);
        case Ok():
          return refused(ProxyRefusal.badAnswer);
      }
    }
  } finally {
    if (!identical(chunk, open)) await chunk.handle.close();
  }
}
