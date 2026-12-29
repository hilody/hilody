import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/cloud/range_tags/range_tag_reader.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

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
    final read = (locator, answer);
    sent.add(locator);
    waiting.add(read);
    // As the real sources do: a cancelled read ends without its answer.
    final unlisten = cancel.listen(() {
      waiting.remove(read);
      answer.complete(const SourceError(SourceErrorKind.cancelled));
    });
    final error = await answer.future;
    unlisten();
    if (error != null) return Err(error);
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
  // The reader's clock, moved on by [gap] before each answer that is none.
  var now = Duration.zero;
  var gap = const Duration(seconds: 10);
  setUp(() async {
    now = Duration.zero;
    gap = const Duration(seconds: 10);
    source = Held();
    cache = await Directory.systemTemp.createTemp('range-unanswered-');
    addTearDown(() => cache.delete(recursive: true));
  });

  RangeTagReader<int> reader() => RangeTagReader<int>(
    source,
    cache,
    'uid',
    (paths) async => {for (final p in paths) p: 1},
    clock: () => now,
  );

  Future<RangeTags<int>> read(
    int files, {
    RangeTagReader<int>? from,
    CancelToken? cancel,
  }) => (from ?? reader()).read([
    for (var i = 0; i < files; i++)
      RemoteEntry(locator: '$i.wav', name: '$i.wav', size: Held.size),
  ], cancel: cancel ?? CancelToken());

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
      if (errors[i] != null) now += gap;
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

  test('reads that fail together cost only their songs', () async {
    gap = Duration.zero;
    final reading = read(40);
    await answer(reading, {for (var i = 0; i < 16; i++) i: timeout});
    final result = await reading;
    expect(result.failures, hasLength(16));
    expect(result.tags, hasLength(24));
  });

  test('two in a row do not end the pass, however long they took', () async {
    gap = const Duration(minutes: 1);
    final reading = read(4);
    await answer(reading, {0: timeout, 1: timeout});
    expect((await reading).failures, hasLength(2));
  });

  test('48 in a row end the pass, however fast they failed', () async {
    gap = Duration.zero;
    final reading = read(64);
    final failed = expectLater(reading, throwsA(same(lost)));
    await answer(reading, {for (var i = 0; i < 64; i++) i: lost});
    await failed;
    expect(source.sent.toSet(), hasLength(48), reason: 'no fourth batch');
  });

  test('a refusal is an answer: the count starts again', () async {
    final reading = read(8);
    const refused = SourceError(SourceErrorKind.unreachable, statusCode: 503);
    await answer(reading, {
      0: timeout,
      1: timeout,
      2: refused,
      3: timeout,
      4: timeout,
    });
    expect((await reading).failures, hasLength(5));
  });

  test('the run goes on into the next read of the same pass', () async {
    final pass = reader();
    var reading = read(2, from: pass);
    await answer(reading, {0: timeout, 1: timeout});
    await reading;
    reading = read(2, from: pass);
    final failed = expectLater(reading, throwsA(same(lost)));
    await answer(reading, {0: lost});
    await failed;
  });

  test('three in a row end the pass, and nothing more is sent', () async {
    final reading = read(8);
    final failed = expectLater(reading, throwsA(same(lost)));
    await answer(reading, {0: timeout, 1: timeout, 2: lost});
    await failed;
    // The five other heads were out already; none of their tails is asked.
    expect(source.sent, hasLength(8));
  });

  test('a pass stopped for want of answers says so in the log', () async {
    final warnings = <String>[];
    final sub = Logger.root.onRecord
        .where((r) => r.level == Level.WARNING)
        .listen((r) => warnings.add(r.message));
    addTearDown(sub.cancel);
    final reading = read(8);
    final failed = expectLater(reading, throwsA(same(lost)));
    await answer(reading, {0: timeout, 1: timeout, 2: lost});
    await failed;
    expect(warnings, [
      'tag pass stopped: 3 requests unanswered over 20 s, last unreachable',
    ]);
  });

  test('the end of the pass cancels the reads still out', () async {
    final cancel = CancelToken();
    var over = false;
    final reading = read(8, cancel: cancel).whenComplete(() => over = true);
    final failed = expectLater(reading, throwsA(same(lost)));
    await until(() => source.waiting.length == 8);
    for (final error in [timeout, timeout, lost]) {
      now += gap;
      source.waiting.removeAt(0).$2.complete(error);
      await pumpEventQueue();
    }
    await until(() => over, what: 'the pass over, five reads unanswered');
    await failed;
    expect(cancel.isCancelled, isFalse);
    expect(cancel.listenerCount, 0);
  });

  test('a cancel reaches the reads out', () async {
    final cancel = CancelToken();
    var over = false;
    final reading = read(4, cancel: cancel).whenComplete(() => over = true);
    final failed = expectLater(
      reading,
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      ),
    );
    await until(() => source.waiting.length == 4);
    cancel.cancel();
    await until(() => over, what: 'the read over, nothing answered');
    await failed;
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
