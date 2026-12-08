import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/domain/online/lookup_outcome.dart';

void main() {
  final t0 = DateTime.utc(2026, 11, 23, 12);
  final soon = t0.add(const Duration(seconds: 30));
  final later = t0.add(const Duration(minutes: 15));

  test('an end with neither time lives until a reset', () {
    expect(const LookupNotFound().liveUntil, isNull);
  });

  test('the wake time alone, or the rest end alone, is the expiry', () {
    expect(LookupNotFound(wakeAt: soon).liveUntil, soon);
    expect(LookupNotFound(restEnd: later).liveUntil, later);
    expect(LookupNotFound(restEnd: later).wakeAt, isNull);
  });

  test('with both, the earlier one is the expiry', () {
    expect(LookupNotFound(wakeAt: soon, restEnd: later).liveUntil, soon);
    expect(LookupNotFound(wakeAt: later, restEnd: soon).liveUntil, soon);
  });

  test('a failed end takes its retry time as the wake time', () {
    final end = LookupFailed(
      reason: LookupFailReason.network,
      asked: 1,
      retryAt: soon,
      restEnd: later,
    );
    expect(end.wakeAt, soon);
    expect(end.liveUntil, soon);
  });

  test('changing one time keeps the other and the kind of end', () {
    final failed = LookupFailed(
      reason: LookupFailReason.needsConfig,
      asked: 2,
      restEnd: later,
    );
    final moved = failed.withWakeAt(soon);
    expect(moved, isA<LookupFailed>());
    expect((moved as LookupFailed).reason, LookupFailReason.needsConfig);
    expect(moved.restEnd, later);
    expect(moved.wakeAt, soon);
    final paused = LookupPaused(soon).withRestEnd(later);
    expect(paused, isA<LookupPaused>());
    expect(paused.wakeAt, soon);
    expect(paused.restEnd, later);
    expect(LookupNotFound(wakeAt: soon).withRestEnd(null).wakeAt, soon);
  });
}
