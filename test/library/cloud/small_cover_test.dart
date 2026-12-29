import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:drift/drift.dart' show OrderingTerm;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/library/data/cloud/cloud_sidecar_cover_import.dart';
import 'package:hilody/src/library/data/cloud/enrich_runner.dart';
import 'package:hilody/src/library/data/cloud/listing_runner.dart';
import 'package:hilody/src/library/domain/cloud/cloud_versions.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/state/cloud/cloud_play_touch.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:logging/logging.dart';

import '../../support/async_settle.dart';
import 'fixture.dart';

/// FLAC files with one picture each, its byte 20 the number of the file.
class _Songs extends Fixture implements RangeReadProvider {
  /// Longer than the head read, unless a test makes it shorter.
  int length = 100000;
  static const size = 250000;

  /// The locator of every read past the head, and of every `fetchCover`.
  final pictureReads = <String>[];
  final asked = <String>[];
  final priorities = <SourcePriority>[];
  var heads = 0;
  bool hasSmall = true;
  final errors = <String, SourceError>{};
  SourceError? rangeError;
  final silent = <String>{};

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
    if (rangeError case final error?) return Err(error);
    if (silent.contains(locator)) {
      return const Err(SourceError(SourceErrorKind.timeout));
    }
    final bytes = Uint8List(endInclusive! - start + 1);
    if (start == 0) {
      heads++;
      bytes.setAll(0, [
        ...'fLaC'.codeUnits,
        134,
        length >> 16,
        (length >> 8) & 255,
        length & 255,
      ]);
      bytes[20] = int.parse(locator.split('.').first);
    } else {
      pictureReads.add(locator);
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
  Future<Result<Uint8List?, SourceError>> fetchCover(
    String locator, {
    SourcePriority priority = SourcePriority.interactive,
    required CancelToken cancel,
  }) async {
    asked.add(locator);
    priorities.add(priority);
    if (errors[locator] case final error?) return Err(error);
    return Ok(
      hasSmall ? Uint8List.fromList([int.parse(locator.split('.')[0])]) : null,
    );
  }
}

class _Thumbs extends _Songs implements ThumbnailProvider {}

/// `small<n>` for the source's picture, `full<n>` for the one in the file.
Future<String?> _extract(String path, {required bool sidecars}) async {
  if (!sidecars) return 'full${(await File(path).readAsBytes())[20]}';
  final small = File('${File(path).parent.path}/cover.jpg');
  return small.existsSync() ? 'small${(await small.readAsBytes())[0]}' : null;
}

void main() {
  late Directory cache;
  late _Songs f;
  late String uid;

  Future<void> start(_Songs source, {int songs = 2}) async {
    f = source;
    addTearDown(f.db.close);
    uid = await f.add();
    await f.repo.addLibraryFolder(uid, '');
    f.probes[''] = const ScanProbe(caps: caps);
    f.files[''] = [
      for (var i = 0; i < songs; i++)
        RemoteEntry(locator: '$i.flac', name: '$i.flac', size: _Songs.size),
    ];
    await ListingRunner(f.db, f).run(uid, CancelToken());
  }

  setUp(() async {
    cache = await Directory.systemTemp.createTemp('small-cover-');
    addTearDown(() => cache.delete(recursive: true));
  });

  EnrichRunner runner() => EnrichRunner.ranged(
    f.db,
    f,
    cache,
    decode: (paths) async => {
      for (final p in paths) p: TagRead(path: p, fields: const TagFields()),
    },
    extract: _extract,
  );

  Future<void> scan() => runner().run(uid, CancelToken());

  Future<List<Track>> rows() => (f.db.select(
    f.db.tracks,
  )..orderBy([(t) => OrderingTerm.asc(t.locator)])).get();
  Future<List<(String?, int)>> covers() async => [
    for (final t in await rows()) (t.coverKey, t.coverScanVersion),
  ];

  Future<void> upgrade(int id) => fetchDeferredCover(
    f.db,
    f,
    cache,
    uid,
    id,
    CancelToken(),
    extract: _extract,
  );

  test('the small picture stands for one the tags did not bring', () async {
    await start(_Thumbs());
    await scan();
    expect(f.asked, ['0.flac', '1.flac']);
    expect(f.priorities, [SourcePriority.scan, SourcePriority.scan]);
    expect(f.pictureReads, isEmpty);
    expect(await covers(), [
      ('small0', cloudCoverDeferred),
      ('small1', cloudCoverDeferred),
    ]);
    final source = await f.db.select(f.db.sources).getSingle();
    expect(await pendingTracks(f.db, source.id), isEmpty);
    await scan();
    expect((f.heads, f.asked.length), (2, 2));
  });

  test('a source without small pictures reads the one in the file', () async {
    await start(_Songs());
    await scan();
    expect(f.asked, isEmpty);
    expect(f.pictureReads, ['0.flac', '1.flac']);
    expect(await covers(), [
      ('full0', cloudCoverVersion),
      ('full1', cloudCoverVersion),
    ]);
  });

  for (final (name, broken) in [
    ('no small picture', null),
    ('a refused one', const SourceError(SourceErrorKind.protocol)),
  ]) {
    test('$name: the picture in the file is read', () async {
      await start(_Thumbs(), songs: 1);
      f.hasSmall = false;
      if (broken != null) f.errors['0.flac'] = broken;
      await scan();
      expect(f.asked, ['0.flac']);
      expect(f.pictureReads, ['0.flac']);
      expect(await covers(), [('full0', cloudCoverVersion)]);
    });
  }

  test('an unanswered question keeps the tags and is asked again', () async {
    await start(_Thumbs());
    f.errors['0.flac'] = const SourceError(SourceErrorKind.timeout);
    final warnings = <String>[];
    final log = Logger.root.onRecord.listen((r) => warnings.add(r.message));
    addTearDown(log.cancel);
    await scan();
    expect(warnings, contains('cloud songs skipped: 1 picture unanswered'));
    final first = (await rows()).first;
    expect(first.tagsVersion, cloudTagsVersion);
    expect((first.coverKey, first.coverScanVersion), (null, 0));
    expect((await covers())[1], ('small1', cloudCoverDeferred));
    expect(f.pictureReads, isEmpty);
    f.errors.clear();
    await scan();
    expect((await covers())[0], ('small0', cloudCoverDeferred));
  });

  test('a saved song whose question is unanswered waits for a play', () async {
    await start(_Thumbs(), songs: 1);
    await f.db.customStatement(
      "UPDATE tracks SET status='remote', in_library=1",
    );
    f.errors['0.flac'] = const SourceError(SourceErrorKind.timeout);
    await scan();
    expect(await covers(), [(null, cloudCoverDeferred)]);
  });

  test('a rate limit of the question ends the pass', () async {
    await start(_Thumbs(), songs: 1);
    f.errors['0.flac'] = const SourceError(SourceErrorKind.rateLimited);
    await expectLater(scan(), throwsA(isA<SourceError>()));
  });

  test('a page that never answers does not hold back the next', () async {
    await start(_Songs(), songs: 70);
    Future<List<Track>> byId() => (f.db.select(
      f.db.tracks,
    )..orderBy([(t) => OrderingTerm.asc(t.id)])).get();
    f.silent.addAll([for (final t in (await byId()).take(64)) t.locator]);
    final enrich = runner();
    await expectLater(
      enrich.run(uid, CancelToken()),
      throwsA(isA<SourceError>()),
    );
    await expectLater(
      enrich.run(uid, CancelToken()),
      throwsA(isA<SourceError>()),
    );
    expect([
      for (final t in (await byId()).skip(64)) t.tagsVersion,
    ], List.filled(6, cloudTagsVersion));
  });

  test('a picture whole in the head is used, nothing asked', () async {
    await start(_Thumbs(), songs: 1);
    f.length = 1000;
    await scan();
    expect(f.asked, isEmpty);
    expect(await covers(), [('full0', cloudCoverVersion)]);
  });

  test('a picture already shown is not replaced by a small one', () async {
    await start(_Thumbs(), songs: 1);
    await f.db.customStatement(
      "UPDATE tracks SET cover_key='sharp', cover_scan_version=1",
    );
    await scan();
    expect(await covers(), [('sharp', cloudCoverVersion)]);
    expect(f.pictureReads, isEmpty);
  });

  test('playing gets the picture in the file, once', () async {
    await start(_Thumbs(), songs: 1);
    await scan();
    final id = (await rows()).single.id;
    f.rangeError = const SourceError(SourceErrorKind.unreachable);
    await upgrade(id);
    expect(await covers(), [('small0', cloudCoverDeferred)]);
    f.rangeError = null;
    await upgrade(id);
    expect(await covers(), [('full0', cloudCoverVersion)]);
    final heads = f.heads;
    await upgrade(id);
    expect(f.heads, heads);
    expect(f.pictureReads, ['0.flac']);
  });

  test('a row waiting for its play is not asked for a small one', () async {
    await start(_Thumbs(), songs: 1);
    await f.db.customStatement('UPDATE tracks SET cover_scan_version=?', [
      cloudCoverDeferred,
    ]);
    final row = (await rows()).single;
    await CloudSidecarCoverImport(
      f.db,
      cache.path,
    ).loadListed(row.sourceId, row.locator, f as _Thumbs, CancelToken());
    expect(f.asked, isEmpty);
  });

  test('another song cancels the picture being fetched', () async {
    await start(_Thumbs());
    await f.db.customStatement('UPDATE tracks SET cover_scan_version=?', [
      cloudCoverDeferred,
    ]);
    final ids = [for (final t in await rows()) t.id];
    final fetches = <(int, CancelToken)>[];
    final open = Completer<void>();
    addTearDown(open.complete);
    final touch = CloudPlayTouch(
      db: f.db,
      touchAccount: (_) async {},
      refreshTrack: (_) async {},
      isAccountReady: (_) => true,
      traitsOf: (_) => const CloudSourceTraits(
        browseView: CloudBrowseView.folder,
        savesCollections: false,
        scansIntoLibrary: true,
        hasFileNames: false,
        refreshesSongs: false,
        loginInKeyring: true,
        songsDirectlyInFolder: true,
      ),
      fetchFileCover: (track, _, cancel) {
        fetches.add((track, cancel));
        return open.future;
      },
    );
    addTearDown(touch.dispose);
    void play(int track, int load) => touch.onOpenedPlaying((
      entryId: 1,
      trackId: TrackId(track),
      loadId: load,
    ));
    play(ids[0], 1);
    await until(() => fetches.length == 1);
    // The same song again, while its picture is on the way.
    play(ids[0], 2);
    await pumpEventQueue();
    expect(fetches, hasLength(1));
    expect(fetches.single.$2.isCancelled, isFalse);
    play(ids[1], 3);
    await until(() => fetches.length == 2);
    expect(fetches.first.$2.isCancelled, isTrue);
    expect(fetches.last.$1, ids[1]);
    expect(fetches.last.$2.isCancelled, isFalse);
  });
}
