import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/library/data/cloud/cloud_cover_redo.dart';
import 'package:hilody/src/library/data/cloud/enrich_runner.dart';
import 'package:hilody/src/library/data/cloud/listing_runner.dart';
import 'package:hilody/src/library/data/cloud/native_cloud_media.dart';
import 'package:hilody/src/library/data/scan/native_cover_maker.dart';
import 'package:hilody/src/library/domain/scan/cover_read.dart';
import 'package:hilody/src/library/domain/scan/native_failure.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/media/domain/cover_colors.dart' as media;
import 'package:hilody/src/storage/domain/cloud/remote_entry.dart';
import 'package:hilody/src/storage/domain/cloud/scan_probe.dart';
import 'package:hilody/src/storage/domain/cloud/source_error.dart';

import 'fixture.dart';

class Covers extends Fixture {
  int requests = 0;
  final errors = <String, SourceError>{};
  final fetched = <String>[];
  @override
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    required CancelToken cancel,
  }) async {
    fetched.add(locator);
    if (errors[locator] case final error?) return Err(error);
    return Ok(Uint8List.fromList([++requests]));
  }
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
  for (final cover in [false, true]) {
    test(
      '${cover ? "cover" : "tag"} errors skip files and leave retries behind new work',
      () async {
        final errors = {
          'song.mp3': SourceError.fromStatus(403),
          'gone': SourceError.fromStatus(404),
          'bad': SourceError.fromStatus(500),
        };
        if (cover) f.errors.addAll(errors);
        f.files['']!.addAll([
          for (final name in ['gone', 'bad', 'good'])
            RemoteEntry(locator: name, name: name),
        ]);
        await ListingRunner(f.db, f).run(uid, CancelToken());
        final reads = <String>[];
        final runner = EnrichRunner(f.db, (track, _) async {
          reads.add(track.locator);
          if (!cover && errors.containsKey(track.locator)) {
            throw errors[track.locator]!;
          }
          return TagRead(path: track.locator);
        }, covers: cover ? CloudCoverRedo(f.db, f, (_) async => 'key') : null);
        expect(await runner.run(uid, CancelToken(), workers: 1), 1);
        for (final track in await f.db.select(f.db.tracks).get()) {
          expect(
            cover ? track.coverScanVersion : track.tagsVersion,
            track.locator == 'good' ? greaterThan(0) : equals(0),
          );
        }
        f.files['']!.add(const RemoteEntry(locator: 'new', name: 'new'));
        await ListingRunner(f.db, f).run(uid, CancelToken());
        final calls = cover ? f.fetched : reads;
        calls.clear();
        await runner.run(uid, CancelToken(), workers: 1);
        expect(calls.first, 'new');
        expect(calls.skip(1), unorderedEquals(errors.keys));
      },
    );
  }
  for (final kind in [
    SourceErrorKind.cancelled,
    SourceErrorKind.rateLimited,
    SourceErrorKind.offline,
    SourceErrorKind.timeout,
    SourceErrorKind.unreachable,
  ]) {
    test('a file request stops the pass on $kind', () async {
      final error = SourceError(kind);
      f.files['']!.add(const RemoteEntry(locator: 'next.mp3', name: 'next'));
      await ListingRunner(f.db, f).run(uid, CancelToken());
      var calls = 0;
      final runner = EnrichRunner(f.db, (_, _) async {
        calls++;
        throw error;
      });
      final cancel = CancelToken();
      await expectLater(
        runner.run(uid, cancel, workers: 1),
        throwsA(same(error)),
      );
      expect(calls, 1);
      expect(cancel.isCancelled, isTrue);
    });
  }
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
  test('NativeCloudMedia.saveCover persists extracted cover colors', () async {
    final dir = await Directory.systemTemp.createTemp('native-cloud-media-');
    addTearDown(() => dir.delete(recursive: true));
    final cloudMedia = NativeCloudMedia(
      dir,
      db: f.db,
      coverMaker: _ColorMaker(
        key: 'bb/0123456789abcdef0123456789abcdef',
        colors: const media.CoverColors(
          seed: 0xFF335577,
          palette: [0xFF335577, 0xFF99BBDD],
        ),
      ),
    );
    final key = await cloudMedia.saveCover(Uint8List.fromList([0x89, 0x50]));
    expect(key, 'bb/0123456789abcdef0123456789abcdef');
    final stored = await coverColorsFor(f.db, key);
    expect(stored, isNotNull);
    expect(stored!.seed, 0xFF335577);
    expect(stored.colors, [0xFF335577, 0xFF99BBDD]);
    expect(stored.version, media.coverColorsVersion);
  });
}

class _ColorMaker implements CoverMaker {
  const _ColorMaker({required this.key, required this.colors});
  final String key;
  final media.CoverColors colors;

  @override
  Future<List<CoverRead>> extract({
    required String cacheDir,
    required List<({int trackId, String path})> items,
    required bool sidecars,
  }) async => [
    for (final item in items)
      CoverRead(
        trackId: item.trackId,
        status: CoverStatus.found,
        key: key,
        made: true,
        colors: colors,
      ),
  ];

  @override
  Future<List<CoverColorsRead>> colorsFor({
    required String cacheDir,
    required List<String> keys,
  }) async => const [];
}
