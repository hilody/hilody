import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/library/data/cloud/enrich_runner.dart';
import 'package:hilody/src/library/data/cloud/listing_runner.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import 'fixture.dart';

/// Every file is a FLAC with a stream header and no picture.
class Ranged extends Fixture implements RangeReadProvider {
  final broken = <String>{};

  @override
  Future<ScanCapabilities> capabilities(
    CancelToken cancel, {
    ScanCapabilities? stored,
  }) async => caps;

  @override
  Future<Result<SourceStreamResponse, SourceError>> openRange(
    String locator, {
    required int start,
    int? endInclusive,
    SourcePriority priority = SourcePriority.playback,
    required CancelToken cancel,
  }) async {
    if (broken.contains(locator)) {
      return const Err(
        SourceError(SourceErrorKind.unreachable, statusCode: 502),
      );
    }
    final bytes = Uint8List(endInclusive! - start + 1);
    if (start == 0 && bytes.length >= 8) {
      bytes.setAll(0, [...'fLaC'.codeUnits, 128, 0, 0, 34]);
    }
    return Ok(
      SourceStreamResponse(
        status: 206,
        headers: {'content-range': 'bytes $start-$endInclusive/100000'},
        body: Stream.value(bytes),
        close: () {},
      ),
    );
  }
}

void main() {
  test('logs each page, and the songs a source error skipped', () async {
    final cache = await Directory.systemTemp.createTemp('enrich-log-');
    addTearDown(() => cache.delete(recursive: true));
    final f = Ranged();
    addTearDown(f.db.close);
    final uid = await f.add();
    await f.repo.addLibraryFolder(uid, '');
    f.probes[''] = const ScanProbe(caps: caps);
    f.files[''] = [
      for (var i = 0; i < 3; i++)
        RemoteEntry(locator: 'song$i.flac', name: 'song$i.flac', size: 100000),
    ];
    await ListingRunner(f.db, f).run(uid, CancelToken());
    f.broken.addAll(['song1.flac', 'song2.flac']);

    final logs = <LogRecord>[];
    final level = Logger.root.level;
    Logger.root.level = Level.ALL;
    final listening = Logger.root.onRecord.listen((r) {
      if (r.loggerName == 'library.cloud.enrich_runner') logs.add(r);
    });
    addTearDown(() async {
      await listening.cancel();
      Logger.root.level = level;
    });
    await EnrichRunner.ranged(
      f.db,
      f,
      cache,
      decode: (paths) async => {
        for (final p in paths) p: TagRead(path: p, fields: const TagFields()),
      },
      extract: (path, {required sidecars}) async => null,
    ).run(uid, CancelToken());

    expect(
      [
        for (final r in logs)
          if (r.level == Level.WARNING) r.message,
      ],
      ['cloud songs skipped: 2 unreachable 502'],
    );
    expect(
      [
        for (final r in logs)
          if (r.level == Level.INFO) r.message.split(' in ').first,
      ],
      ['cloud page: 1 of 3 songs'],
    );
  });
}
