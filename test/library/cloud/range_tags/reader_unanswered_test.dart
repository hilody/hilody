import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/cloud/range_tags/range_tag_reader.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../support/async_settle.dart';

/// WAV files (a head and a tail read each), every read answered by the test.
class Held implements StorageProvider {
  static const size = 250000;

  /// The reads sent and not answered yet, oldest first.
  final waiting = <(String, Completer<SourceError?>)>[];
  final sent = <String>[];

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) async {
    final answer = Completer<SourceError?>();
    sent.add(locator);
    waiting.add((locator, answer));
    if (await answer.future case final error?) return Err(error);
    return Ok(
      SourceStreamResponse(
        status: 206,
        headers: {'content-range': 'bytes $start-$endInclusive/$size'},
        body: Stream.value(Uint8List(endInclusive! - start + 1)),
        close: () {},
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

const timeout = SourceError(SourceErrorKind.timeout);
const lost = SourceError(SourceErrorKind.unreachable);

void main() {
  late Held source;
  late Directory cache;
  setUp(() async {
    source = Held();
    cache = await Directory.systemTemp.createTemp('range-unanswered-');
    addTearDown(() => cache.delete(recursive: true));
  });

  Future<RangeTags<int>> read(int files) =>
      RangeTagReader<int>(
        source,
        cache,
        'uid',
        (paths) async => {for (final p in paths) p: 1},
      ).read([
        for (var i = 0; i < files; i++)
          RemoteEntry(locator: '$i.wav', name: '$i.wav', size: Held.size),
      ], cancel: CancelToken());

  /// Answers one read at a time, in the order sent, until [reading] ends:
  /// [errors] by the number of the answer.
  Future<void> answer(
    Future<Object?> reading,
    Map<int, SourceError> errors,
  ) async {
    var over = false;
    unawaited(
      reading.then((_) {}, onError: (_) {}).whenComplete(() {
        over = true;
      }),
    );
    for (var i = 0; ; i++) {
      await until(() => over || source.waiting.isNotEmpty);
      if (over) return;
      source.waiting.removeAt(0).$2.complete(errors[i]);
      await pumpEventQueue();
    }
  }

  test('a read without an answer costs only its song', () async {
    final reading = read(4);
    await answer(reading, {1: timeout});
    final result = await reading;
    expect(result.failures, {'1.wav': RangeTagFailure.source});
    expect(result.errors['1.wav']?.kind, SourceErrorKind.timeout);
    expect(result.tags.keys, ['0.wav', '2.wav', '3.wav']);
  });

  test('an answered read starts the count again', () async {
    final reading = read(8);
    await answer(reading, {0: timeout, 1: lost, 3: timeout, 4: lost});
    expect((await reading).failures, hasLength(4));
  });

  test('three in a row end the pass, and nothing more is sent', () async {
    final reading = read(8);
    final failed = expectLater(reading, throwsA(same(lost)));
    await answer(reading, {0: timeout, 1: timeout, 2: lost});
    await failed;
    // The five other heads were out already; none of their tails is asked.
    expect(source.sent, hasLength(8));
  });

  test('the count runs on into the next batch', () async {
    final reading = read(40);
    final failed = expectLater(reading, throwsA(same(timeout)));
    // Batch one is 32 answers: its last two are tails that get none.
    await answer(reading, {30: timeout, 31: timeout, 32: timeout});
    await failed;
    expect(source.sent.toSet(), hasLength(32), reason: 'no third batch');
  });

  test('a rate limit ends the pass at once', () async {
    const limited = SourceError(SourceErrorKind.rateLimited);
    final reading = read(20);
    final failed = expectLater(reading, throwsA(same(limited)));
    await answer(reading, {0: limited});
    await failed;
    expect(source.sent, hasLength(16));
  });
}
