import 'dart:async';

import 'package:hilody/src/library/domain/scan_status.dart';

/// Records every `rescan` (its `full` flag in [requests]), then:
/// - throws [failure] when set (the request is still recorded);
/// - waits for [gate] when set (the request is recorded first, so a test can
///   see the call while it hangs). Complete the gate to let it return.
// reuse-ok: test-fake: the shared fake
class FakeScanCommands implements LibraryScanCommands {
  /// `full` of each call, in order.
  final List<bool> requests = [];

  int get rescans => requests.length;

  /// Calls of `rescanUnreadable`.
  int retries = 0;

  @override
  Future<void> rescanUnreadable() async => retries++;

  Object? failure;
  Completer<void>? gate;

  @override
  Future<void> rescan({bool full = false}) async {
    requests.add(full);
    if (failure != null) throw failure!;
    final gate = this.gate;
    if (gate != null) await gate.future;
  }
}
