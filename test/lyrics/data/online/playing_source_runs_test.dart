import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/data/online/playing_source_runs.dart';
import 'package:kanaru/src/lyrics/data/online/source_run.dart';
import 'package:kanaru/src/lyrics/domain/online/playing_run.dart';

void main() {
  late PlayingSourceRuns runs;
  late List<Map<String, PlayingRun>> published;
  setUp(() {
    published = [];
    runs = PlayingSourceRuns(onChanged: published.add);
  });

  test('begin marks running; an answer clears it and the failure', () {
    final t = runs.begin('k');
    expect(runs.isRunning('k'), isTrue);
    runs.failed(t, PlayingRunFailure.network);
    expect(runs.of('k'), const PlayingRun(failure: PlayingRunFailure.network));
    final t2 = runs.begin('k');
    // The failure is kept while the next run goes.
    expect(
      runs.of('k'),
      const PlayingRun(running: true, failure: PlayingRunFailure.network),
    );
    runs.answered(t2);
    expect(runs.of('k'), isNull);
    expect(runs.all, isEmpty);
  });

  test('an abandoned run keeps the old failure', () {
    runs.failed(runs.begin('k'), PlayingRunFailure.rateLimited);
    runs.abandoned(runs.begin('k'));
    expect(
      runs.of('k'),
      const PlayingRun(failure: PlayingRunFailure.rateLimited),
    );
  });

  test('overlapping tickets: the old one never clears or fails the new', () {
    final old = runs.begin('k');
    final fresh = runs.begin('k');
    runs.failed(old, PlayingRunFailure.noAnswer);
    expect(runs.isRunning('k'), isTrue);
    expect(runs.of('k')!.failure, isNull);
    runs.answered(fresh);
    expect(runs.of('k'), isNull);
  });

  test('overlapping tickets, the new one ends first', () {
    final old = runs.begin('k');
    final fresh = runs.begin('k');
    runs.failed(fresh, PlayingRunFailure.network);
    runs.answered(old);
    expect(runs.of('k'), const PlayingRun(failure: PlayingRunFailure.network));
  });

  test('ending a ticket twice is harmless', () {
    final t = runs.begin('k');
    runs.failed(t, PlayingRunFailure.network);
    final again = runs.begin('k');
    runs.abandoned(t);
    runs.failed(t, PlayingRunFailure.noAnswer);
    expect(runs.isRunning('k'), isTrue);
    runs.answered(again);
    runs.answered(again);
    expect(runs.of('k'), isNull);
  });

  test('clearFailures drops failures, a running run stays running', () {
    runs.failed(runs.begin('a'), PlayingRunFailure.network);
    runs.failed(runs.begin('b'), PlayingRunFailure.network);
    final b = runs.begin('b');
    runs.clearFailures();
    expect(runs.of('a'), isNull);
    expect(runs.of('b'), const PlayingRun(running: true));
    runs.answered(b);
    expect(runs.all, isEmpty);
  });

  test('every change is published; no change publishes nothing', () {
    final t = runs.begin('k');
    final n = published.length;
    runs.clearFailures();
    expect(published.length, n);
    runs.answered(t);
    expect(published.last, isEmpty);
  });

  test('failures map from kinds and skips', () {
    expect(failureOfKind(SourceFailKind.network), PlayingRunFailure.network);
    expect(
      failureOfKind(SourceFailKind.rateLimited),
      PlayingRunFailure.rateLimited,
    );
    expect(failureOfKind(SourceFailKind.server), PlayingRunFailure.noAnswer);
    expect(failureOfKind(SourceFailKind.invalid), PlayingRunFailure.noAnswer);
    expect(
      failureOfSkip(SourceSkip.needsConfig),
      PlayingRunFailure.needsConfig,
    );
    expect(failureOfSkip(SourceSkip.paused), PlayingRunFailure.rateLimited);
    for (final s in [
      SourceSkip.busy,
      SourceSkip.unavailable,
      SourceSkip.pluginChanged,
    ]) {
      expect(failureOfSkip(s), PlayingRunFailure.noAnswer);
    }
  });
}
