import 'dart:async';

import '../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import '../proxy/install_watcher.dart';
import '../../../playback/data/stream_proxy/loopback_listener.dart';
import '../../../playback/data/stream_proxy/proxy_limits.dart';

/// Waits up to `readyWait` for the first rows snapshot and the first bind;
/// binds again first when the server is down. True when both are there.
Future<bool> waitUntilReady({
  required InstallWatcher watcher,
  required LoopbackListener listener,
  required OpenClock clock,
  required ProxyLimits limits,
  required void Function() bind,
}) async {
  bool ok() => watcher.isReady && listener.port != null;
  if (ok()) return true;
  bind();
  final done = Completer<void>();
  final timer = clock.timer(limits.readyWait, () {
    if (!done.isCompleted) done.complete();
  });
  unawaited(
    Future.wait([watcher.ready, listener.ready]).then((_) {
      if (!done.isCompleted) done.complete();
    }, onError: (Object _) {}),
  );
  await done.future;
  timer.cancel();
  return ok();
}
