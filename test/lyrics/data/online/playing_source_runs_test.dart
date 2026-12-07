import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/lyrics/data/online/playing_source_runs.dart';
import 'package:kanaru/src/lyrics/data/online/source_run.dart';
import 'package:kanaru/src/lyrics/domain/online/lyrics_source.dart';
import 'package:kanaru/src/lyrics/domain/online/playing_run.dart';

final _source = LyricsSource(
  id: 'own',
  name: 'Own',
  version: 1,
  origin: LyricsSourceOrigin.repo,
  enabled: true,
);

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
    runs.failed(t, PlayingRunFailure.network, _source);
    expect(
      runs.of('k'),
      PlayingRun(failure: PlayingRunFailure.network, failureOn: _source),
    );
    final t2 = runs.begin('k');
    // The failure is kept while the next run goes.
    expect(
      runs.of('k'),
      PlayingRun(
        running: true,
        failure: PlayingRunFailure.network,
        failureOn: _source,
      ),
    );
    runs.answered(t2);
    expect(runs.of('k'), isNull);
    expect(runs.all, isEmpty);
  });

  test('an abandoned run keeps the old failure', () {
    runs.failed(runs.begin('k'), PlayingRunFailure.rateLimited, _source);
    runs.abandoned(runs.begin('k'));
    expect(
      runs.of('k'),
      PlayingRun(failure: PlayingRunFailure.rateLimited, failureOn: _source),
    );
  });

  test('two runs of one item at once are refused', () {
    runs.begin('k');
    expect(() => runs.begin('k'), throwsAssertionError);
    runs.begin('other');
  });

  test('ending a ticket twice is harmless', () {
    final t = runs.begin('k');
    runs.failed(t, PlayingRunFailure.network, _source);
    final again = runs.begin('k');
    runs.abandoned(t);
    runs.failed(t, PlayingRunFailure.noAnswer, _source);
    expect(runs.isRunning('k'), isTrue);
    runs.answered(again);
    runs.answered(again);
    expect(runs.of('k'), isNull);
  });

  test('whenEnded completes with how the running run ended', () async {
    expect(runs.whenEnded('k'), isNull);
    final t = runs.begin('k');
    final end = runs.whenEnded('k')!;
    runs.failed(t, PlayingRunFailure.network, _source);
    expect(await end, PlayingRunEnd.failed);
    expect(runs.whenEnded('k'), isNull);
    final t2 = runs.begin('k');
    final end2 = runs.whenEnded('k')!;
    runs.abandoned(t2);
    expect(await end2, PlayingRunEnd.abandoned);
    final t3 = runs.begin('k');
    final end3 = runs.whenEnded('k')!;
    runs.answered(t3);
    expect(await end3, PlayingRunEnd.answered);
  });

  test('every change is published; no change publishes nothing', () {
    final t = runs.begin('k');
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
