import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/library/data/cloud/cloud_cover_redo.dart';
import 'package:kanaru/src/library/data/cloud/enrich_runner.dart';
import 'package:kanaru/src/library/data/cloud/listing_runner.dart';
import 'package:kanaru/src/library/domain/scan/native_failure.dart';
import 'package:kanaru/src/library/domain/scan/tag_read.dart';
import 'package:kanaru/src/storage/domain/cloud/remote_entry.dart';
import 'package:kanaru/src/storage/domain/cloud/scan_probe.dart';
import 'package:kanaru/src/storage/domain/cloud/source_error.dart';

import 'fixture.dart';

class Covers extends Fixture {
  int requests = 0;
  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  }) async => Ok(Uint8List.fromList([++requests]));
}

void main() {
  late Covers f;
  late String uid;
  Future<Track> row() => f.db.select(f.db.tracks).getSingle();
  setUp(() async {
    f = Covers();
    addTearDown(f.db.close);
    uid = await f.add();
    await f.repo.addLibraryFolder(uid, '');
    f.probes[''] = const ScanProbe(caps: caps);
    f.files[''] = [const RemoteEntry(locator: 'song.mp3', name: 'song')];
    await ListingRunner(f.db, f).run(uid, CancelToken());
  });
  test('revision changed during read discards obsolete tags', () async {
    final runner = EnrichRunner(f.db, (track, _) async {
      await f.db.customStatement("UPDATE tracks SET revision='new'");
      return TagRead(
        path: track.locator,
        fields: const TagFields(title: 'obsolete'),
      );
    });
    expect(await runner.run(uid, CancelToken()), 0);
    expect((await row()).title, 'song');
    expect((await row()).tagsVersion, 0);
  });
  test(
    'transient failure retries next pass, permanent failure settles',
    () async {
      var requests = 0;
      final runner = EnrichRunner(
        f.db,
        (track, _) async => TagRead(
          path: track.locator,
          error: NativeFailure(kind: 'bad', transient: requests++ == 0),
        ),
      );
      await runner.run(uid, CancelToken());
      expect((await row()).tagsVersion, 0);
      await runner.run(uid, CancelToken());
      expect((await row()).scanError, 'bad');
      expect((await row()).tagsVersion, greaterThan(0));
      await runner.run(uid, CancelToken());
      expect(requests, 2);
    },
  );
  test('cache eviction refreshes only cover', () async {
    var reads = 0;
    final covers = CloudCoverRedo(
      f.db,
      f,
      (bytes) async => 'cover${bytes.first}',
    );
    final runner = EnrichRunner(f.db, (track, _) async {
      reads++;
      return TagRead(
        path: track.locator,
        fields: const TagFields(title: 'Title'),
      );
    }, covers: covers);
    expect(await runner.run(uid, CancelToken()), 1);
    expect((await row()).title, 'Title');
    expect((await row()).coverKey, 'cover1');
    await runner.run(uid, CancelToken());
    expect(f.requests, 1);
    await covers.evicted('cover1');
    await runner.run(uid, CancelToken());
    expect((await row()).coverKey, 'cover2');
    expect(reads, 1);
  });
}
