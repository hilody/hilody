import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/library/data/cloud/cloud_cover_redo.dart';
import 'package:hilody/src/library/data/cloud/enrich_runner.dart';
import 'package:hilody/src/library/data/cloud/listing_runner.dart';
import 'package:hilody/src/library/data/cloud/native_cloud_media.dart';
import 'package:hilody/src/library/data/scan/native_cover_maker.dart';
import 'package:hilody/src/library/domain/cloud/cloud_versions.dart';
import 'package:hilody/src/library/domain/scan/cover_read.dart';
import 'package:hilody/src/library/domain/scan/native_failure.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/media/domain/cover_colors.dart' as media;
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody/src/playback/state/cover_providers.dart';
import 'package:hilody/src/storage/domain/cloud/remote_entry.dart';
import 'package:hilody/src/storage/domain/cloud/scan_probe.dart';
import 'package:hilody/src/storage/domain/cloud/source_error.dart';

import '../../database/support/test_db.dart';
import '../../support/async_settle.dart';
import '../../support/memory_settings_store.dart';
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
  test(
    'pendingTracks selects evicted saved remote WebDAV rows with a cover key',
    () async {
      final track = await row();
      await f.db.customStatement(
        "UPDATE tracks SET status='remote', in_library=1, tags_version=?, "
        "cover_key='aa/0123456789abcdef0123456789abcdef', cover_scan_version=0 "
        'WHERE id=?',
        [cloudTagsVersion, track.id],
      );
      final pending = await pendingTracks(
        f.db,
        track.sourceId,
        includePresent: false,
      );
      expect(pending.map((t) => t.id), [track.id]);
    },
  );
  test('recoverEvictedCloudCovers schedules WebDAV present and remote rows separately from Subsonic', () async {
    const davPresentKey = 'aa/0123456789abcdef0123456789abcdef';
    const davRemoteKey = 'bb/0123456789abcdef0123456789abcdef';
    const subsonicKey = 'cc/0123456789abcdef0123456789abcdef';

    final presentTrack = await row();
    await f.db.customStatement(
      'UPDATE tracks SET cover_key=?, cover_scan_version=? WHERE id=?',
      [davPresentKey, cloudCoverVersion, presentTrack.id],
    );

    final davRemoteSource = await addSource(
      f.db,
      kind: SourceKind.webdav,
      uid: 'dav-remote-only',
    );
    final davRemoteTrack = await addTrack(
      f.db,
      davRemoteSource,
      locator: 'remote/song.flac',
      status: TrackStatus.remote,
    );
    await f.db.customStatement(
      'UPDATE tracks SET in_library=1, cover_key=?, cover_scan_version=? WHERE id=?',
      [davRemoteKey, cloudCoverVersion, davRemoteTrack],
    );

    final subSource = await addSource(
      f.db,
      kind: SourceKind.subsonic,
      uid: 'sub-account',
    );
    final subTrack = await addTrack(
      f.db,
      subSource,
      locator: 'song-42',
      status: TrackStatus.remote,
    );
    await f.db.customStatement(
      'UPDATE tracks SET in_library=1, cover_key=?, cover_scan_version=? WHERE id=?',
      [subsonicKey, cloudCoverVersion, subTrack],
    );
    await upsertTrackDetails(
      f.db,
      TrackDetailsCompanion(
        trackId: Value(subTrack),
        coverSrc: const Value('al-42'),
      ),
    );

    final scheduledPresent = <String>[];
    final recoveredDavRemote = <String>[];
    final recoveredSubsonic = <(int, String, String)>[];

    await recoverEvictedCloudCovers(
      f.db,
      [davPresentKey, davRemoteKey, subsonicKey, 'not-a-valid-key'],
      cancel: CancelToken(),
      scheduleWebDavPresent: (accountUid) async {
        scheduledPresent.add(accountUid);
      },
      recoverWebDavRemote: (accountUid) async {
        recoveredDavRemote.add(accountUid);
      },
      recoverSubsonicRemote: (sourceId, accountUid, ref, _) async {
        recoveredSubsonic.add((sourceId, accountUid, ref));
      },
    );

    expect(scheduledPresent, [uid]);
    expect(recoveredDavRemote, ['dav-remote-only']);
    expect(recoveredSubsonic, [(subSource, 'sub-account', 'al-42')]);

    final updated = {
      for (final t in await f.db.select(f.db.tracks).get()) t.id: t,
    };
    expect(updated[presentTrack.id]!.coverScanVersion, 0);
    expect(updated[davRemoteTrack]!.coverScanVersion, 0);
    expect(updated[subTrack]!.coverScanVersion, 0);
  });
  test('cloudSyncProvider reacts to coverMissesProvider and recovers evicted WebDAV cover', () async {
    const oldKey = 'dd/0123456789abcdef0123456789abcdef';
    const newKey = 'ee/0123456789abcdef0123456789abcdef';
    final track = await row();
    await f.db.customStatement(
      'UPDATE tracks SET tags_version=?, cover_key=?, cover_scan_version=? WHERE id=?',
      [cloudTagsVersion, oldKey, cloudCoverVersion, track.id],
    );
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(f.db),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        cloudCoverMissDebounceProvider.overrideWithValue(Duration.zero),
        cloudServicesProvider.overrideWithValue((
          factory: (kind, address, user, {password, storedAuth}) => f,
          decode: (locator, _) async => TagRead(path: locator),
          saveCover: (_) async => newKey,
          metered: () => false,
        )),
      ],
    );
    addTearDown(container.dispose);
    container.read(cloudSyncProvider);
    container.read(coverMissesProvider).report(oldKey);
    await until(() async => (await row()).coverKey == newKey);
    expect((await row()).coverScanVersion, cloudCoverVersion);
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
