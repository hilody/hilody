import 'dart:async';

import '../../../playback/data/remote_open_coordinator.dart' show OpenClock;
import '../../../playback/domain/remote_playback.dart' show RemoteFailure;
import 'refresh_result.dart';

/// [shared] or `noTime` at [deadline], whichever comes first. A run that
/// throws becomes a failure from [gateDown].
Future<RefreshResult> boundedRefresh(
  Future<RefreshResult> shared,
  DateTime deadline,
  OpenClock clock,
  RemoteFailure Function() gateDown,
) {
  final out = Completer<RefreshResult>();
  final wait = deadline.difference(clock.now());
  final timer = clock.timer(wait.isNegative ? Duration.zero : wait, () {
    if (!out.isCompleted) {
      out.complete(const RefreshRefused(RefreshRefusal.noTime));
    }
  });
  shared.then(
    (r) {
      timer.cancel();
      if (!out.isCompleted) out.complete(r);
    },
    onError: (Object _) {
      timer.cancel();
      if (!out.isCompleted) out.complete(RefreshFailed(gateDown()));
    },
  );
  return out.future;
}
