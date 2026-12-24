import 'dart:async';

/// Polls [done] (sync or async) every [interval] of real time until it holds,
/// or throws naming [what] and [timeout]. For pure Dart tests on real I/O,
/// isolates and timers; the poll interval is the toolkit's allowed sleep.
///
/// Not for a `testWidgets` body: use `until` with `tester:` of the app's
/// `test/support/async_settle.dart`.
// reuse-ok: test-settle-def: this is the toolkit definition
Future<void> until(
  FutureOr<bool> Function() done, {
  Duration timeout = const Duration(seconds: 10),
  Duration interval = const Duration(milliseconds: 5),
  String what = 'condition',
}) async {
  final clock = Stopwatch()..start();
  while (!await done()) {
    if (clock.elapsed > timeout) {
      throw StateError('$what not met within $timeout');
    }
    // reuse-ok: test-real-sleep: toolkit: the poll interval of until itself
    await Future<void>.delayed(interval);
  }
}
