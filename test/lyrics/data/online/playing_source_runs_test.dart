import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/lyrics/data/online/playing_source_runs.dart';
import 'package:hilody/src/lyrics/data/online/source_run.dart';
import 'package:hilody/src/lyrics/domain/online/lyrics_source.dart';
import 'package:hilody/src/lyrics/domain/online/playing_run.dart';
import 'package:hilody/src/lyrics/domain/online/source_item.dart';

final _source = LyricsSource(
  id: 'own',
  name: 'Own',
  version: 1,
  origin: LyricsSourceOrigin.repo,
  enabled: true,
);

const _other = LyricsSource(
  id: 'own',
  name: 'Own',
  version: 2,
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

  group('the retry intent', () {
    test('a failed tap sets it; begin and an abandoned run keep it', () {
      runs.failed(
        runs.begin('k'),
        PlayingRunFailure.network,
        _source,
        wanted: true,
      );
      expect(runs.of('k')!.wanted, isTrue);
      final t = runs.begin('k');
      expect(runs.of('k')!.wanted, isTrue);
      runs.abandoned(t);
      expect(runs.of('k')!.wanted, isTrue);
    });

    test('a failed automatic run keeps it, so does a changed source', () {
      runs.failed(
        runs.begin('k'),
        PlayingRunFailure.network,
        _source,
        wanted: true,
      );
      runs.failed(runs.begin('k'), PlayingRunFailure.noAnswer, _source);
      expect(runs.of('k')!.wanted, isTrue);
      expect(runs.of('k')!.failure, PlayingRunFailure.noAnswer);
      runs.failed(runs.begin('k'), PlayingRunFailure.noAnswer, _other);
      expect(runs.of('k')!.wanted, isTrue);
      expect(runs.of('k')!.failureOn, _other);
    });

    test('an automatic failure alone does not set it', () {
      runs.failed(runs.begin('k'), PlayingRunFailure.network, _source);
      expect(runs.of('k')!.wanted, isFalse);
      runs.failed(runs.begin('k'), PlayingRunFailure.network, _source);
      expect(runs.of('k')!.wanted, isFalse);
    });

    test('an answer clears it', () {
      runs.failed(
        runs.begin('k'),
        PlayingRunFailure.network,
        _source,
        wanted: true,
      );
      runs.answered(runs.begin('k'));
      expect(runs.of('k'), isNull);
    });

    test('it is part of the value', () {
      const a = PlayingRun(failure: PlayingRunFailure.network);
      const b = PlayingRun(failure: PlayingRunFailure.network, wanted: true);
      expect(a, isNot(b));
      expect(a.hashCode, isNot(b.hashCode));
    });

    test('a change of it alone is published', () {
      runs.failed(runs.begin('k'), PlayingRunFailure.network, _source);
      published.clear();
      runs.failed(
        runs.begin('k'),
        PlayingRunFailure.network,
        _source,
        wanted: true,
      );
      expect(published.last['k']!.wanted, isTrue);
    });
  });

  group('passed over', () {
    final own = _source.withItem(
      const SourceItem(installId: 'own', account: null, itemId: 'i1'),
    );
    test('is bound to the source value and to the item', () {
      expect(runs.wasPassedOver(own), isFalse);
      runs.passOver(own);
      expect(runs.wasPassedOver(own), isTrue);
      expect(
        runs.wasPassedOver(
          _other.withItem(
            const SourceItem(installId: 'own', account: null, itemId: 'i1'),
          ),
        ),
        isFalse,
      );
      expect(
        runs.wasPassedOver(
          _source.withItem(
            const SourceItem(installId: 'own', account: null, itemId: 'i2'),
          ),
        ),
        isFalse,
      );
    });

    test('publishes nothing; runs do not drop it, forgetting does', () {
      runs.passOver(own);
      expect(published, isEmpty);
      final key = own.item!.cacheKey;
      runs.failed(runs.begin(key), PlayingRunFailure.network, own);
      runs.answered(runs.begin(key));
      expect(runs.wasPassedOver(own), isTrue);
      runs.forgetPassedOver(own);
      expect(runs.wasPassedOver(own), isFalse);
      expect(published.last, isEmpty);
    });

    test('a source without an item is never noted', () {
      runs.passOver(_source);
      expect(runs.wasPassedOver(_source), isFalse);
    });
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
