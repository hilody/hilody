import 'dart:async';

import '../../plugins/data/run/run_cancel.dart';

/// Runs [body] with a [RunCancel] that fires when the tool call is [cancelled]
/// (polled every [pollInterval]) or [deadlineAt] passes; the second argument
/// says whether the deadline has passed.
Future<T> withToolCancelScope<T>({
  required bool Function() cancelled,
  required DateTime deadlineAt,
  required DateTime Function() now,
  required Duration pollInterval,
  required Future<T> Function(RunCancel cancel, bool Function() isTimedOut)
  body,
}) async {
  final cancel = RunCancel();
  var timedOut = false;
  bool isExpired() => timedOut || !deadlineAt.isAfter(now());

  final poll = Timer.periodic(pollInterval, (_) {
    if (cancelled()) cancel.cancel();
  });
  final remaining = deadlineAt.difference(now());
  Timer? deadline;
  if (remaining <= Duration.zero) {
    timedOut = true;
    cancel.cancel();
  } else {
    deadline = Timer(remaining, () {
      timedOut = true;
      cancel.cancel();
    });
  }
  try {
    return await body(cancel, isExpired);
  } finally {
    poll.cancel();
    deadline?.cancel();
  }
}
