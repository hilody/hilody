import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/cloud/cloud_sidecars.dart';
import 'package:hilody/src/library/data/cloud/range_tags/folder_cover_pass.dart';
import 'package:hilody/src/library/data/cloud/range_tags/range_tag_reader.dart';
import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../support/async_settle.dart';

/// FLAC files with one picture each, answered past the head by the test.
class Pictures implements StorageProvider {
  Pictures(this.covers, {this.length = 100000});

  /// The picture of each file, by locator.
  final Map<String, int> covers;
  final int length;
  final errors = <String, SourceError>{};

  /// The locator of every read of a picture, in order.
  final reads = <String>[];
  var active = 0, peak = 0;

  /// The reads of a picture not answered yet.
  final waiting = <String, Completer<void>>{};

  /// Answers the reads once [together] of them are out, round by round.
  Future<void> answer(List<int> together) async {
    for (final count in together) {
      await until(() => waiting.length == count, what: '$count reads at once');
      final now = [...waiting.values];
      waiting.clear();
      for (final read in now) {
        read.complete();
      }
    }
  }

  int get size => length + 150000;

  List<RemoteEntry> get entries => [
    for (final path in covers.keys)
      RemoteEntry(locator: path, name: path.split('/').last, size: size),
  ];

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) async {
    final bytes = Uint8List(endInclusive! - start + 1)
      ..fillRange(0, endInclusive - start + 1, 7);
    if (start == 0) {
      bytes.setAll(0, [
        ...'fLaC'.codeUnits,
        134,
        length >> 16,
        (length >> 8) & 255,
        length & 255,
      ]);
      bytes[20] = covers[locator]!;
    } else {
      reads.add(locator);
      peak = max(peak, ++active);
      await (waiting[locator] = Completer<void>()).future;
      active--;
      final error = errors[locator];
      if (error != null) return Err(error);
    }
    return Ok(
      SourceStreamResponse(
        status: 206,
        headers: {'content-range': 'bytes $start-$endInclusive/$size'},
        body: Stream.value(bytes),
        close: () {},
      ),
    );
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  late Directory cache;
  late FolderCoverPass pass;
  var extracted = 0;
  var now = Duration.zero;

  setUp(() async {
    cache = await Directory.systemTemp.createTemp('range-pictures-');
    addTearDown(() => cache.delete(recursive: true));
    extracted = 0;
  });

  Future<RangeTags<int>> read(Pictures source) {
    pass = FolderCoverPass(CloudSidecars(), (path, {required sidecars}) async {
      // The picture is whole in the mirror.
      final data = await File(path).readAsBytes();
      expect(data[source.length + 7], 7);
      extracted++;
      return 'key${data[20]}';
    });
    return RangeTagReader<int>(
      source,
      cache,
      'uid',
      (paths) async => {for (final p in paths) p: 1},
      covers: pass,
      clock: () => now,
    ).read(source.entries, cancel: CancelToken());
  }

  void cleaned() =>
      expect(cache.listSync(recursive: true).whereType<File>(), isEmpty);

  test(
    'fetches four pictures at once, each picture of a folder once',
    () async {
      final source = Pictures({
        for (var i = 0; i < 8; i++) 'A/$i.flac': i,
        // The same pictures again, in this batch and in the next one.
        for (var i = 8; i < 16; i++) 'A/$i.flac': i % 8,
        'A/16.flac': 0,
        'A/17.flac': 7,
      });
      final reading = read(source);
      await source.answer([4, 4]);
      final result = await reading;
      expect(source.peak, 4);
      expect(source.reads, [for (var i = 0; i < 8; i++) 'A/$i.flac']);
      expect(extracted, 8);
      expect(result.tags, hasLength(18));
      expect(result.failures, isEmpty);
      for (final MapEntry(:key, :value) in source.covers.entries) {
        expect(pass.coverFor(key), 'key$value', reason: key);
      }
      cleaned();
    },
  );

  test('fetches a picture over 8 MiB alone', () async {
    final source = Pictures({
      for (var i = 0; i < 3; i++) 'A/$i.flac': i,
    }, length: 9 * 1024 * 1024);
    final reading = read(source);
    await source.answer([1, 1, 1]);
    await reading;
    expect(source.peak, 1);
    expect(extracted, 3);
    cleaned();
  });

  test('a picture that fails costs only its song, and one read', () async {
    final source = Pictures({for (var i = 0; i < 6; i++) 'A/$i.flac': i})
      ..errors['A/1.flac'] = const SourceError(
        SourceErrorKind.unreachable,
        statusCode: 502,
      );
    final reading = read(source);
    await source.answer([4, 2]);
    final result = await reading;
    expect(result.failures, {'A/1.flac': RangeTagFailure.source});
    expect(result.errors['A/1.flac']?.statusCode, 502);
    expect(source.reads.where((l) => l == 'A/1.flac'), hasLength(1));
    expect(extracted, 5);
    cleaned();
  });

  test('three pictures in a row without an answer end the pass', () async {
    final source = Pictures({for (var i = 0; i < 8; i++) 'A/$i.flac': i});
    for (var i = 0; i < 3; i++) {
      source.errors['A/$i.flac'] = const SourceError(SourceErrorKind.timeout);
    }
    final reading = read(source);
    final failed = expectLater(reading, throwsA(isA<SourceError>()));
    await until(() => source.waiting.length == 4);
    for (var i = 0; i < 3; i++) {
      now = Duration(seconds: 10 * i);
      source.waiting.remove('A/$i.flac')!.complete();
      await pumpEventQueue();
    }
    await source.answer([3]);
    await failed;
    expect(source.reads, hasLength(6), reason: 'none after the third');
    cleaned();
  });

  test('a failure of the source ends every read before the files go', () async {
    final source = Pictures({for (var i = 0; i < 8; i++) 'A/$i.flac': i})
      ..errors['A/0.flac'] = const SourceError(SourceErrorKind.rateLimited);
    var over = false;
    final reading = read(source).whenComplete(() => over = true);
    final failed = expectLater(
      reading,
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.rateLimited,
        ),
      ),
    );
    await until(() => source.waiting.length == 4);
    source.waiting.remove('A/0.flac')!.complete();
    await pumpEventQueue();
    expect(over, isFalse, reason: 'three reads still write to the files');
    await source.answer([3]);
    await failed;
    expect(source.active, 0);
    expect(source.reads, hasLength(4), reason: 'no read starts after it');
    cleaned();
  });
}
