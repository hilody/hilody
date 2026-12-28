import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/database/state/database_providers.dart';
import 'package:hilody/src/library/data/cloud/enrich_runner.dart';
import 'package:hilody/src/library/data/cloud/listing_runner.dart';
import 'package:hilody/src/library/data/scan/library_passes.dart'
    as library_passes;
import 'package:hilody/src/library/data/scan/native_cover_maker.dart';
import 'package:hilody/src/library/domain/cloud/cloud_versions.dart';
import 'package:hilody/src/library/domain/scan/album_grouping.dart';
import 'package:hilody/src/library/domain/scan/cover_read.dart';
import 'package:hilody/src/library/domain/scan/read_rules.dart';
import 'package:hilody/src/library/domain/scan/tag_read.dart';
import 'package:hilody/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:hilody/src/library/state/cloud/cloud_sync_controller.dart';
import 'package:hilody/src/media/domain/cover_colors.dart' as media;
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/platform/state/platform_providers.dart';
import 'package:hilody/src/platform/state/settings_providers.dart';
import 'package:hilody_webdav/testing.dart';

import 'package:hilody_source_api/hilody_source_api.dart';

import '../../../database/support/test_db.dart';
import '../../../support/memory_settings_store.dart';
import '../../../support/test_app_paths.dart';
import '../fixture.dart';
import '../../../support/test_cloud_connections.dart';

void main() {
  late Fixture fixture;
  late String uid;
  late Directory cache;
  late WebDavProvider provider;
  final calls = <String>[];
  final files = <String, String>{};
  final gone = <String>{};
  var overflow = false, lateLimit = false, unsave = false;
  var tree = false;
  var revision = 'first';
  var range = true;
  final failures = <String>{};
  var artKey = 'art';
  var extracts = 0;
  var decodes = 0;
  Future<List<Track>> rows() => fixture.db.select(fixture.db.tracks).get();
  Future<void> favorite(int id) async {
    await fixture.db.customStatement(
      "INSERT OR IGNORE INTO playlists(uid,name,kind,created_at,updated_at) VALUES('favorites','Favorites','favorites',1,1)",
    );
    await fixture.db.customStatement(
      "INSERT INTO playlist_entries(uid,playlist_id,track_id,sort_key,added_at,updated_at) SELECT 'favorite',id,?,'a',1,1 FROM playlists WHERE kind='favorites'",
      [id],
    );
  }

  Future<int> list() =>
      ListingRunner(fixture.db, provider).run(uid, CancelToken());
  EnrichRunner enrich() => EnrichRunner.ranged(
    fixture.db,
    provider,
    cache,
    decode: (paths) async {
      decodes++;
      if (unsave) {
        await fixture.db.customStatement("UPDATE tracks SET in_library=0");
      }
      for (final p in paths) {
        final file = File(p);
        expect(await file.length(), 100000);
        expect((await file.readAsBytes())[65000], 0);
      }
      return {
        for (final p in paths)
          p: TagRead(
            path: p,
            fields: const TagFields(title: 'decoded'),
          ),
      };
    },
    extract: (path, {required sidecars}) async {
      extracts++;
      expect(sidecars, true);
      return File('${File(path).parent.path}/cover.jpg').existsSync()
          ? artKey
          : null;
    },
  );
  setUp(() async {
    fixture = Fixture();
    addTearDown(fixture.db.close);
    uid = await fixture.add();
    await fixture.repo.addLibraryFolder(uid, 'a');
    cache = await Directory.systemTemp.createTemp();
    addTearDown(() => cache.delete(recursive: true));
    artKey = 'art';
    overflow = lateLimit = unsave = false;
    tree = false;
    revision = 'first';
    range = true;
    extracts = decodes = 0;
    files.clear();
    failures.clear();
    gone.clear();
    calls.clear();
    provider = WebDavProvider(
      await serve(addTearDown, (req) async {
        await req.drain<void>();
        final key = req.uri.path.substring(5);
        final depth = req.headers.value('depth');
        final res = req.response;
        if (depth != null) {
          calls.add('$depth $key');
          if (gone.contains(key)) {
            res.statusCode = 404;
          } else {
            res.statusCode = 207;
            final prefix = key.isEmpty ? '' : '$key/';
            final extra = tree ? '<fileid>123</fileid>' : '';
            final xml = StringBuffer(
              item(
                prefix,
                etag: key == 'a/sub' ? 'abc' : revision,
                extra: extra,
              ),
            );
            if (depth != '0') {
              if (key == '') {
                xml.write(item('sample.flac'));
              } else {
                if (tree && key == 'a') xml.write(item('a/sub/', extra: extra));
                if (overflow && key == 'b') {
                  xml.write(item('b/large/') + item('b/later/'));
                }
                if (key == 'b/large') {
                  for (var i = 0; i < 20001; i++) {
                    xml.write(item('b/large/$i'));
                  }
                }
                for (final e in files.entries) {
                  if (!e.key.startsWith(prefix) ||
                      e.key.substring(prefix.length).contains('/')) {
                    continue;
                  }
                  xml.write(
                    item(
                      e.key,
                      etag: e.value,
                      extra:
                          '<getcontentlength>${e.key.contains("huge") ? 500000 : 100000}</getcontentlength>${tree ? "<fileid>${e.value}</fileid>" : ""}',
                    ),
                  );
                }
              }
            }
            if (lateLimit && depth == 'infinity' && key == 'a') {
              xml.write(item('a/too-long', etag: 'x' * 70000));
            }
            res.write(multi(xml.toString()));
          }
        } else if (key.endsWith('.jpg')) {
          calls.add('cover $key');
          if (failures.contains(key)) {
            res.statusCode = 500;
          } else {
            res.add([1, 2, 3]);
          }
        } else {
          final header = req.headers.value('range');
          calls.add('$header $key');
          if (failures.contains(key)) {
            res.statusCode = 502;
          } else if (key.contains('gone')) {
            res.statusCode = 404;
          } else if (!range) {
            res.statusCode = 200;
          } else {
            res.statusCode = 206;
            final end = int.parse(header!.split('-').last);
            final length = key.contains('huge') ? 500000 : 100000;
            res.headers.set('content-range', 'bytes 0-$end/$length');
            res.add(
              Uint8List(end + 1)..setAll(
                0,
                end == 0
                    ? [0]
                    : key.contains('huge')
                    ? [...'fLaC'.codeUnits, 132, 5, 0, 0]
                    : [...'fLaC'.codeUnits, 128, 0, 0, 34],
              ),
            );
          }
        }
        await res.close();
      }),
    );
  });
  test('second absent probe waits for other roots while an oversized sibling is skipped', () async {
    tree = true;
    await fixture.repo.addLibraryFolder(uid, 'b');
    files['a/song.flac'] = '1';
    await list();
    gone.add('a');
    await list();
    overflow = true;
    revision = 'second';
    files['b/later/song.flac'] = '2';
    await list();
    expect(
      {for (final t in await rows()) t.locator: t.status},
      {'a/song.flac': 'present', 'b/later/song.flac': 'present'},
    );
    overflow = false;
    revision = 'third';
    await list();
    expect(
      (await rows()).singleWhere((t) => t.locator == 'a/song.flac').status,
      'missing',
    );
  });

  test(
    'hidden duplicates do not force an unchanged subtree to reopen',
    () async {
      tree = true;
      files['a/sub/song.flac'] = '1';
      await list();
      await fixture.db.customStatement("UPDATE tracks SET status='hidden'");
      calls.clear();
      revision = 'changed';
      await list();
      expect(calls, ['0 a', '1 a']);
    },
  );

  test('late infinity fallback counts unique tracks and nodes once', () async {
    for (var i = 0; i < 255; i++) {
      files['a/$i.flac'] = '$i';
    }
    lateLimit = true;
    await ListingRunner(
      fixture.db,
      provider,
      maxEntries: 255,
      maxNodes: 1,
    ).run(uid, CancelToken());
    expect(calls, contains('1 a'));
    expect(await rows(), hasLength(255));
  });

  test('a failed cover fetch leaves only its folder pending', () async {
    await fixture.repo.addLibraryFolder(uid, 'b');
    files.addAll({
      'a/song.flac': '1',
      'a/song2.flac': '2',
      'a/cover.jpg': '3',
      'b/song.flac': '4',
    });
    failures.add('a/cover.jpg');
    await list();
    expect(await enrich().run(uid, CancelToken()), 1);
    expect(
      {for (final t in await rows()) t.locator: t.tagsVersion},
      {'a/song.flac': 0, 'a/song2.flac': 0, 'b/song.flac': cloudTagsVersion},
    );
    expect(calls.where((c) => c == 'cover a/cover.jpg'), hasLength(1));
  });

  test('a failing folder sidecar is fetched once and does not trip batch rate limit', () async {
    await fixture.repo.addLibraryFolder(uid, 'b');
    for (var i = 0; i < 16; i++) {
      files['a/song$i.flac'] = '$i';
    }
    files['a/cover.jpg'] = 'bad';
    files['b/song.flac'] = 'ok';
    failures.add('a/cover.jpg');
    await list();
    calls.clear();
    expect(await enrich().run(uid, CancelToken()), 1);
    expect(calls.where((c) => c == 'cover a/cover.jpg'), hasLength(1));
    final byLocator = {for (final t in await rows()) t.locator: t};
    expect(byLocator['b/song.flac']!.tagsVersion, cloudTagsVersion);
    for (var i = 0; i < 16; i++) {
      expect(byLocator['a/song$i.flac']!.tagsVersion, 0);
    }
  });

  test(
    'removing a saved remote track during decode prevents tag writes',
    () async {
      files['a/song.flac'] = '1';
      await list();
      await favorite((await rows()).single.id);
      await fixture.repo.removeLibraryFolder(uid, 'a');
      unsave = true;
      await enrich().run(uid, CancelToken());
      expect(decodes, 1);
      expect((await rows()).single.tagsVersion, 0);
    },
  );

  test(
    'a whole batch of server failures backs off before the next batch',
    () async {
      for (var i = 0; i < 40; i++) {
        files['a/$i.flac'] = '$i';
      }
      failures.addAll(files.keys);
      await list();
      calls.clear();
      await expectLater(
        enrich().run(uid, CancelToken()),
        throwsA(
          isA<SourceError>().having(
            (e) => e.kind,
            'kind',
            SourceErrorKind.rateLimited,
          ),
        ),
      );
      expect(calls, hasLength(16));
    },
  );

  test(
    'cover replacement at the same path and deletion invalidate cached artwork',
    () async {
      files.addAll({'a/song.flac': '1', 'a/cover.jpg': 'old'});
      await list();
      await enrich().run(uid, CancelToken());
      expect((await rows()).single.coverKey, 'art');
      artKey = 'replacement';
      files['a/cover.jpg'] = 'new';
      await list();
      await enrich().run(uid, CancelToken());
      expect((await rows()).single.coverKey, 'replacement');
      files.remove('a/cover.jpg');
      await list();
      await enrich().run(uid, CancelToken());
      expect((await rows()).single.coverKey, isNull);
    },
  );

  test('embedded cover replacement and removal without a sidecar update cached artwork', () async {
    String? embedded = 'embedded-v1';
    EnrichRunner runner() => EnrichRunner.ranged(
      fixture.db,
      provider,
      cache,
      decode: (paths) async => {
        for (final p in paths)
          p: TagRead(
            path: p,
            fields: const TagFields(title: 'decoded'),
          ),
      },
      extract: (path, {required sidecars}) async => embedded,
    );

    files['a/song.flac'] = 'v1';
    await list();
    await runner().run(uid, CancelToken());
    expect((await rows()).single.coverKey, 'embedded-v1');
    expect((await rows()).single.coverScanVersion, cloudCoverVersion);

    embedded = 'embedded-v2';
    files['a/song.flac'] = 'v2';
    await list();
    await runner().run(uid, CancelToken());
    expect((await rows()).single.coverKey, 'embedded-v2');
    expect((await rows()).single.coverScanVersion, cloudCoverVersion);

    embedded = null;
    files['a/song.flac'] = 'v3';
    await list();
    await runner().run(uid, CancelToken());
    expect((await rows()).single.coverKey, isNull);
    expect((await rows()).single.coverScanVersion, cloudCoverVersion);
  });

  for (final embedded in [null, 'embedded']) {
    test(
      "the source's small picture and a file whose picture is $embedded",
      () async {
        files['a/song.flac'] = 'v1';
        await list();
        await fixture.db.customStatement(
          "UPDATE tracks SET cover_key='small', cover_scan_version=?",
          [cloudThumbnailBeforePass],
        );
        await EnrichRunner.ranged(
          fixture.db,
          provider,
          cache,
          decode: (paths) async => {
            for (final p in paths)
              p: TagRead(
                path: p,
                fields: const TagFields(title: 'decoded'),
              ),
          },
          extract: (path, {required sidecars}) async => embedded,
        ).run(uid, CancelToken());
        final row = (await rows()).single;
        expect(row.coverKey, embedded ?? 'small');
        expect(
          row.coverScanVersion,
          embedded == null ? cloudThumbnailAsked : cloudCoverVersion,
        );
      },
    );
  }

  test(
    'full scan preserves stored range support after a sample server error',
    () async {
      files['a/song.flac'] = '1';
      await list();
      failures.add('sample.flac');
      calls.clear();
      provider = WebDavProvider(provider.client);
      await ListingRunner(
        fixture.db,
        provider,
      ).run(uid, CancelToken(), full: true);
      expect(calls, contains('bytes=0-0 sample.flac'));
      expect((await provider.capabilities(CancelToken())).rangeReads, isTrue);
      calls.clear();
      provider = WebDavProvider(provider.client);
      await list();
      expect((await provider.capabilities(CancelToken())).rangeReads, isTrue);
      expect(calls, ['0 a', 'infinity a']);
    },
  );

  test(
    'saved-only remote rows respect servers without range support',
    () async {
      range = false;
      files['a/song.flac'] = '1';
      await list();
      await favorite((await rows()).single.id);
      await fixture.repo.removeLibraryFolder(uid, 'a');
      expect((await rows()).single.inLibrary, 1);
      calls.clear();
      provider = WebDavProvider(provider.client);
      expect(await enrich().run(uid, CancelToken()), 0);
      expect(calls.where((c) => c.endsWith('a/song.flac')), isEmpty);
    },
  );

  test(
    'fresh rclone provider matches renamed saved tracks by size and etag',
    () async {
      files['a/song.flac'] = 'song';
      await list();
      final id = (await rows()).single.id;
      await favorite(id);
      await fixture.db.customStatement('UPDATE tracks SET in_library=1');
      files
        ..clear()
        ..['a/new.flac'] = 'song';
      expect(calls, contains('bytes=0-0 sample.flac'));
      calls.clear();
      provider = WebDavProvider(provider.client);
      await list();
      expect(calls, ['0 a', 'infinity a']);
      final track = (await rows()).single;
      expect(track.id, id);
      final link = await fixture.db
          .customSelect(
            "SELECT track_id FROM playlist_entries WHERE uid='favorite' AND deleted_at IS NULL",
          )
          .getSingle();
      expect(link.read<int>('track_id'), track.id);
      expect(track.inLibrary, 1);
      expect(track.locator, 'a/new.flac');
    },
  );
  test('one changed root probe skips an unchanged Nextcloud subtree without stealing its track', () async {
    tree = true;
    files['a/sub/song.flac'] = 'song';
    await list();
    final id = (await rows()).single.id;
    revision = 'changed';
    files['a/other.flac'] = 'song';
    calls.clear();
    await list();
    expect(calls, ['0 a', '1 a']);
    final tracks = await rows();
    expect(tracks.length, 2);
    expect(tracks.singleWhere((t) => t.id == id).locator, 'a/sub/song.flac');
    expect(tracks.map((t) => t.status), everyElement('present'));
  });
  test(
    'two consecutive absent probes mark only the deleted folder missing',
    () async {
      await fixture.repo.addLibraryFolder(uid, 'b');
      files.addAll({'a/song.flac': 'a', 'b/song.flac': 'b'});
      await list();
      for (final absent in [true, false, true]) {
        if (absent) {
          gone.add('a');
        } else {
          gone.clear();
        }
        await list();
        expect((await rows()).map((t) => t.status), everyElement('present'));
      }
      await list();
      expect(
        {for (final t in await rows()) t.locator: t.status},
        {'a/song.flac': 'missing', 'b/song.flac': 'present'},
      );
    },
  );
  test(
    'a sole missing root can be confirmed even after losing the cursor',
    () async {
      files['a/song.flac'] = '1';
      await list();
      await fixture.db.customStatement(
        'UPDATE source_mounts SET scan_cursor=NULL',
      );
      gone.add('a');
      await list();
      expect((await rows()).single.status, 'present');
      await list();
      expect((await rows()).single.status, 'missing');
    },
  );

  test(
    'an unchanged branch with missing tracks is rechecked before retention',
    () async {
      tree = true;
      files['a/sub/song.flac'] = 'song';
      await list();
      await fixture.db.customStatement(
        "UPDATE tracks SET status='missing',missing_since=1",
      );
      calls.clear();
      revision = 'changed';
      await list();
      expect(calls, contains('1 a/sub'));
      expect((await rows()).single.status, 'present');
    },
  );

  test(
    'a permanent metadata budget failure settles once with the filename',
    () async {
      files['a/huge.flac'] = '1';
      await list();
      expect(await enrich().run(uid, CancelToken()), 1);
      final t = (await rows()).single;
      expect(t.title, 'huge');
      expect(t.scanError, 'budget');
      expect(t.tagsVersion, cloudTagsVersion);
      expect(await enrich().run(uid, CancelToken()), 0);
    },
  );
  test('sidecars persist across restart and a missing file spares the rest of the range batch', () async {
    files.addAll({
      'a/song.flac': '1',
      'a/gone.flac': '2',
      'a/next.flac': '3',
      'a/Song.lrc': '4',
      'a/cover.jpg': '5',
    });
    await list();
    provider = WebDavProvider(provider.client);
    expect(await enrich().run(uid, CancelToken()), 2);
    expect(decodes, 1);
    expect(extracts, 1);
    expect(calls.where((s) => s.startsWith('cover ')), ['cover a/cover.jpg']);
    expect(calls, contains('bytes=0-32767 a/song.flac'));
    for (final t in await rows()) {
      if (t.locator.contains('gone')) {
        expect(t.tagsVersion, 0);
        continue;
      }
      expect(t.title, 'decoded');
      expect(t.coverKey, 'art');
      expect(t.coverScanVersion, cloudCoverVersion);
    }
    final details = await fixture.db
        .customSelect(
          'SELECT lrc_locator FROM track_details WHERE lrc_locator IS NOT NULL',
        )
        .getSingle();
    expect(details.read<String>('lrc_locator'), 'a/Song.lrc');
  });
  test(
    'a server ignoring the range probe receives no enrichment requests',
    () async {
      range = false;
      files['a/song.flac'] = '1';
      await list();
      calls.clear();
      final container = ProviderContainer(
        overrides: [
          appDatabaseProvider.overrideWithValue(fixture.db),
          appPathsProvider.overrideWithValue(TestAppPaths.single(cache)),
          cloudServicesProvider.overrideWithValue((
            connections: fixture.repo.connections,
            decode: (locator, _) async => fail('unexpected prefix decoder'),
            saveCover: (_) async => fail('unexpected cover fetch'),
            metered: () => false,
          )),
        ],
      );
      addTearDown(container.dispose);
      final runner = container.read(cloudSyncProvider).enrich(provider);
      expect(await runner.run(uid, CancelToken()), 0);
      expect(calls, isEmpty);
    },
  );
  test(
    'only pending saved remote rows are read without listing or promotion',
    () async {
      files.addAll({
        'a/song.flac': '1',
        'a/control.flac': '2',
        'a/current.flac': '3',
      });
      await list();
      await favorite(
        (await rows()).singleWhere((t) => t.locator == 'a/song.flac').id,
      );
      await fixture.db.customStatement(
        "UPDATE tracks SET in_library=1 WHERE locator<>'a/song.flac'",
      );
      await fixture.repo.removeLibraryFolder(uid, 'a');
      await fixture.db.customStatement(
        "UPDATE tracks SET in_library=0 WHERE locator='a/control.flac'",
      );
      await fixture.db.customStatement(
        "UPDATE tracks SET tags_version=? WHERE locator='a/current.flac'",
        [cloudTagsVersion],
      );
      calls.clear();
      expect(await enrich().run(uid, CancelToken()), 1);
      expect(calls, ['bytes=0-32767 a/song.flac']);
      final tracks = await rows();
      final saved = tracks.singleWhere((t) => t.locator == 'a/song.flac');
      expect(saved.title, 'decoded');
      expect(saved.tagsVersion, cloudTagsVersion);
      expect(saved.status, 'remote');
      expect(saved.inLibrary, 1);
      expect(
        tracks.singleWhere((t) => t.locator == 'a/control.flac').tagsVersion,
        0,
      );
    },
  );
  test('enrichment resolves VA folder scope for WebDAV compilations', () async {
    files['a/va.flac'] = '1';
    await list();
    final runner = EnrichRunner.ranged(
      fixture.db,
      provider,
      cache,
      runLibraryPasses: (keys) => library_passes.runLibraryPasses(
        fixture.db,
        grouping: AlbumGrouping.defaults,
        baseTitleKeys: keys,
      ),
      decode: (paths) async => {
        for (final p in paths)
          p: TagRead(
            path: p,
            fields: const TagFields(
              title: 'Hit',
              artists: ['Artist A'],
              album: 'Greatest Hits',
              compilation: true,
            ),
          ),
      },
      extract: (path, {required sidecars}) async => null,
    );
    expect(await runner.run(uid, CancelToken()), 1);
    final track = (await rows()).single;
    expect(
      track.albumArtistKey,
      vaArtistKey(vaAlbumScope(track.sourceId, 'a')),
    );
  });

  test('enrichment applies custom read rules, album grouping, and saves cover colors', () async {
    files.addAll({'a/split.flac': '1', 'a/cover.jpg': '2'});
    await list();
    final maker = _FakeCoverMaker(
      key: 'aa/0123456789abcdef0123456789abcdef',
      colors: const media.CoverColors(
        seed: 0xFF224466,
        palette: [0xFF224466, 0xFF88AACC],
      ),
    );
    final runner = EnrichRunner.ranged(
      fixture.db,
      provider,
      cache,
      coverMaker: maker,
      readRules: () => LibraryReadRules(separators: const ['~']),
      runLibraryPasses: (keys) => library_passes.runLibraryPasses(
        fixture.db,
        grouping: const AlbumGrouping(byAlbumArtist: false, byYear: true),
        baseTitleKeys: keys,
      ),
      decode: (paths) async => {
        for (final p in paths)
          p: TagRead(
            path: p,
            fields: const TagFields(
              title: 'Duet',
              artists: ['Alpha ~ Beta'],
              album: 'Shared',
              year: 2024,
            ),
          ),
      },
    );
    expect(await runner.run(uid, CancelToken()), 1);
    final track = (await rows()).single;
    final artists = await (fixture.db.select(
      fixture.db.trackArtists,
    )..where((a) => a.trackId.equals(track.id))).get();
    expect(artists.map((a) => a.artistName), ['Alpha', 'Beta']);
    expect(track.albumArtistKey, '');
    expect(
      track.albumTitleKey,
      albumTitleKeyWith(
        baseTitleKey: groupKey('Shared'),
        byYear: true,
        year: 2024,
      ),
    );
    expect(track.coverKey, 'aa/0123456789abcdef0123456789abcdef');
    final stored = await coverColorsFor(
      fixture.db,
      'aa/0123456789abcdef0123456789abcdef',
    );
    expect(stored, isNotNull);
    expect(stored!.seed, 0xFF224466);
    expect(stored.colors, [0xFF224466, 0xFF88AACC]);
    expect(stored.version, media.coverColorsVersion);
  });

  test(
    'a missing saved MP4 under an unchanged child survives GC as remote',
    () async {
      tree = true;
      const locator = 'a/sub/saved.mp4';
      files['a/keep.flac'] = 'keep';
      files[locator] = 'saved';
      await list();
      expect(calls, contains('1 a/sub'));

      final id = await addTrack(
        fixture.db,
        (await rows()).single.sourceId,
        locator: locator,
        status: TrackStatus.missing,
      );
      await fixture.db.customStatement(
        'UPDATE tracks SET in_library=1 WHERE id=?',
        [id],
      );

      calls.clear();
      revision = 'changed';
      await list();
      expect(calls, contains('1 a/sub'));
      final saved = (await rows()).singleWhere((t) => t.locator == locator);
      expect(saved.id, id);
      expect(saved.status, TrackStatus.remote);
      expect(saved.inLibrary, 1);
      expect(saved.missingSince, isNull);

      await collectOrphanTracks(
        fixture.db,
        now: DateTime.now().millisecondsSinceEpoch + missingGraceMs + 1,
      );
      expect(
        (await rows()).singleWhere((t) => t.id == id).status,
        TrackStatus.remote,
      );
    },
  );

  for (final depth1 in [false, true]) {
    test(
      'policy-excluded saved songs survive as remote past GC grace period (${depth1 ? "depth1" : "infinity"})',
      () async {
        final source = await (fixture.db.select(
          fixture.db.sources,
        )..where((s) => s.uid.equals(uid))).getSingle();
        final serverCalls = <String>[];
        final modeProvider = WebDavProvider(
          await serve(addTearDown, (req) async {
            await req.drain<void>();
            final key = req.uri.path.substring(5);
            final depth = req.headers.value('depth');
            final res = req.response;
            if (depth != null) {
              serverCalls.add('$depth $key');
              if (depth == 'infinity' && depth1) {
                res.statusCode = 403;
                await res.close();
                return;
              }
              res.statusCode = 207;
              final prefix = key.isEmpty ? '' : '$key/';
              final extra = depth1 ? '<fileid>dir-$key</fileid>' : '';
              final xml = StringBuffer(item(prefix, etag: 'r1', extra: extra));
              if (depth != '0') {
                if (key == '') {
                  xml.write(item('sample.flac', etag: 's0'));
                } else if (key == 'a') {
                  xml.write(
                    item(
                          'a/keep.flac',
                          etag: 'e-keep',
                          extra:
                              '<getcontentlength>1000</getcontentlength>${depth1 ? "<fileid>f-keep</fileid>" : ""}',
                        ) +
                        item(
                          'a/saved_lib.mp4',
                          etag: 'e-saved',
                          extra:
                              '<getcontentlength>1000</getcontentlength>${depth1 ? "<fileid>f-saved</fileid>" : ""}',
                        ) +
                        item(
                          'a/fav.mp4',
                          etag: 'e-fav',
                          extra:
                              '<getcontentlength>1000</getcontentlength>${depth1 ? "<fileid>f-fav</fileid>" : ""}',
                        ) +
                        item(
                          'a/unsaved.mp4',
                          etag: 'e-unsaved',
                          extra:
                              '<getcontentlength>1000</getcontentlength>${depth1 ? "<fileid>f-unsaved</fileid>" : ""}',
                        ) +
                        item('a/@Recycle/', etag: 'e-rec', extra: extra),
                  );
                  if (depth == 'infinity') {
                    xml.write(
                      item(
                            'a/@Recycle/playlist.mp3',
                            etag: 'e-pl',
                            extra: '<getcontentlength>1000</getcontentlength>',
                          ) +
                          item(
                            'a/@Recycle/unsaved.mp3',
                            etag: 'e-rec-u',
                            extra: '<getcontentlength>1000</getcontentlength>',
                          ),
                    );
                  }
                }
              }
              res.write(multi(xml.toString()));
            } else {
              res.statusCode = 206;
              res.headers.set('content-range', 'bytes 0-0/1000');
              res.add([0]);
            }
            await res.close();
          }),
        );

        Future<int> seedPresent(
          String locator, {
          bool inLibrary = false,
        }) async {
          final id = await addTrack(
            fixture.db,
            source.id,
            locator: locator,
            status: TrackStatus.present,
            now: 1000,
          );
          if (inLibrary) {
            await fixture.db.customStatement(
              'UPDATE tracks SET in_library=1 WHERE id=?',
              [id],
            );
          }
          return id;
        }

        final savedLibId = await seedPresent(
          'a/saved_lib.mp4',
          inLibrary: true,
        );
        final favId = await seedPresent('a/fav.mp4');
        final playlistId = await seedPresent('a/@Recycle/playlist.mp3');
        final unsavedMp4Id = await seedPresent('a/unsaved.mp4');
        final unsavedRecycleId = await seedPresent('a/@Recycle/unsaved.mp3');

        await favorite(favId);
        final regularPlaylist = await fixture.db.customInsert(
          "INSERT INTO playlists(uid,name,created_at,updated_at) VALUES('reg-list','Regular',1,1)",
        );
        await fixture.db.customStatement(
          "INSERT INTO playlist_entries(uid,playlist_id,track_id,sort_key,added_at,updated_at) VALUES('reg-entry',?,?,'a',1,1)",
          [regularPlaylist, playlistId],
        );

        final originalUids = {for (final t in await rows()) t.id: t.uid};

        await ListingRunner(fixture.db, modeProvider).run(uid, CancelToken());

        if (depth1) {
          expect(serverCalls, contains('1 a'));
          expect(serverCalls, isNot(contains('1 a/@Recycle')));
        } else {
          expect(serverCalls, contains('infinity a'));
        }

        final afterList = {for (final t in await rows()) t.locator: t};
        expect(afterList['a/keep.flac']!.status, TrackStatus.present);

        for (final (locator, id) in [
          ('a/saved_lib.mp4', savedLibId),
          ('a/fav.mp4', favId),
          ('a/@Recycle/playlist.mp3', playlistId),
        ]) {
          final track = afterList[locator]!;
          expect(track.id, id);
          expect(track.uid, originalUids[id]);
          expect(track.status, TrackStatus.remote);
          expect(track.inLibrary, 1);
          expect(track.lib, 1);
          expect(track.missingSince, isNull);
        }

        expect(afterList['a/unsaved.mp4']!.id, unsavedMp4Id);
        expect(afterList['a/unsaved.mp4']!.status, TrackStatus.missing);
        expect(afterList['a/@Recycle/unsaved.mp3']!.id, unsavedRecycleId);
        expect(
          afterList['a/@Recycle/unsaved.mp3']!.status,
          TrackStatus.missing,
        );

        final dayEight =
            DateTime.now().millisecondsSinceEpoch +
            missingGraceMs +
            const Duration(days: 1).inMilliseconds;
        await fixture.db.customStatement(
          'UPDATE source_mounts SET last_scan_at=?',
          [dayEight],
        );
        final collected = await collectOrphanTracks(fixture.db, now: dayEight);
        expect(collected, 2);

        final afterGc = {for (final t in await rows()) t.locator: t};
        expect(
          afterGc.keys,
          unorderedEquals([
            'a/keep.flac',
            'a/saved_lib.mp4',
            'a/fav.mp4',
            'a/@Recycle/playlist.mp3',
          ]),
        );
        expect(afterGc['a/saved_lib.mp4']!.id, savedLibId);
        expect(afterGc['a/fav.mp4']!.id, favId);
        expect(afterGc['a/@Recycle/playlist.mp3']!.id, playlistId);

        final favLink = await fixture.db
            .customSelect(
              "SELECT track_id FROM playlist_entries WHERE uid='favorite' AND deleted_at IS NULL",
            )
            .getSingle();
        expect(favLink.read<int>('track_id'), favId);
        final regLink = await fixture.db
            .customSelect(
              "SELECT track_id FROM playlist_entries WHERE uid='reg-entry' AND deleted_at IS NULL",
            )
            .getSingle();
        expect(regLink.read<int>('track_id'), playlistId);
      },
    );
  }

  test('compilation folder extracts distinct per-track embedded art while reusing matching art and folder default', () async {
    Uint8List flacWithPicture(int picLen, int fillByte, String mime) {
      final data = Uint8List(150000)
        ..setAll(0, [
          ...'fLaC'.codeUnits,
          134, // last block + PICTURE (type 6)
          (picLen >> 16) & 0xFF,
          (picLen >> 8) & 0xFF,
          picLen & 0xFF,
          0, 0, 0, 3, // front cover
          0, 0, 0, mime.length, ...mime.codeUnits,
        ])
        ..fillRange(16 + mime.length, 8 + picLen, fillByte);
      return data;
    }

    final plainFlac = Uint8List(150000)
      ..setAll(0, [...'fLaC'.codeUnits, 128, 0, 0, 34]);
    final blobs = <String, Uint8List>{
      'a/t1.flac': flacWithPicture(60000, 0x11, 'image/jpeg'),
      'a/t2.flac': flacWithPicture(80000, 0x22, 'image/png'),
      'a/t3.flac': flacWithPicture(80000, 0x22, 'image/png'),
      'a/t4.flac': flacWithPicture(60000, 0x33, 'image/png'),
      'a/t5.flac': plainFlac,
    };
    final gapRequests = <String>[];
    final compProvider = WebDavProvider(
      await serve(addTearDown, (req) async {
        await req.drain<void>();
        final key = req.uri.path.substring(5);
        final depth = req.headers.value('depth');
        final res = req.response;
        if (depth != null) {
          res.statusCode = 207;
          final prefix = key.isEmpty ? '' : '$key/';
          final xml = StringBuffer(item(prefix, etag: 'r1'));
          if (depth != '0') {
            if (key == '') {
              xml.write(item('sample.flac'));
            } else if (key == 'a') {
              for (final e in blobs.entries) {
                xml.write(
                  item(
                    e.key,
                    etag: 'e-${e.key}',
                    extra:
                        '<getcontentlength>${e.value.length}</getcontentlength>',
                  ),
                );
              }
            }
          }
          res.write(multi(xml.toString()));
        } else {
          final header = req.headers.value('range')!;
          final ends = header.substring(6).split('-').map(int.parse).toList();
          if (ends.first > 0) gapRequests.add('$key:$header');
          final blob = blobs[key] ?? plainFlac;
          res.statusCode = 206;
          res.headers.set(
            'content-range',
            'bytes ${ends.first}-${ends.last}/${blob.length}',
          );
          res.add(blob.sublist(ends.first, ends.last + 1));
        }
        await res.close();
      }),
    );

    await ListingRunner(fixture.db, compProvider).run(uid, CancelToken());
    var extractCalls = 0;
    final runner = EnrichRunner.ranged(
      fixture.db,
      compProvider,
      cache,
      decode: (paths) async => {
        for (final p in paths)
          p: TagRead(
            path: p,
            fields: const TagFields(title: 'Track'),
          ),
      },
      extract: (path, {required sidecars}) async {
        extractCalls++;
        final data = await File(path).readAsBytes();
        final marker = data[40000];
        return 'art-${marker.toRadixString(16)}';
      },
    );
    expect(await runner.run(uid, CancelToken()), 5);

    final byLocator = {for (final t in await rows()) t.locator: t};
    expect(byLocator['a/t1.flac']!.coverKey, 'art-11');
    expect(byLocator['a/t2.flac']!.coverKey, 'art-22');
    expect(byLocator['a/t3.flac']!.coverKey, 'art-22');
    // Same picture length as t1 (60000) but different MIME/bytes.
    expect(byLocator['a/t4.flac']!.coverKey, 'art-33');
    // No embedded art inherits the folder default cover.
    expect(byLocator['a/t5.flac']!.coverKey, 'art-11');
    // Only 3 distinct embedded pictures fetched and extracted (t1, t2, t4);
    // t3 reused t2's signature and t5 inherited the folder default.
    expect(extractCalls, 3);
    expect(gapRequests, [
      'a/t1.flac:bytes=32768-60007',
      'a/t2.flac:bytes=32768-80007',
      'a/t4.flac:bytes=32768-60007',
    ]);
  });

  test('rows with an older cloud cover version and stale key are re-extracted once and replaced', () async {
    files.addAll({'a/song.flac': '1', 'a/cover.jpg': '2'});
    await list();
    final track = (await rows()).single;
    await fixture.db.customStatement(
      "UPDATE tracks SET tags_version=?, cover_key='old-broken-key', cover_scan_version=1 WHERE id=?",
      [cloudTagsVersion, track.id],
    );

    artKey = 'healed-cover-key';
    expect(await enrich().run(uid, CancelToken()), 1);
    final healed = (await rows()).single;
    expect(healed.coverKey, 'healed-cover-key');
    expect(healed.coverScanVersion, cloudCoverVersion);
    expect(cloudCoverVersion, greaterThan(1));

    // Re-extracted once only.
    expect(await enrich().run(uid, CancelToken()), 0);

    // Re-extraction returning no cover also clears a stale key.
    await fixture.db.customStatement(
      "UPDATE tracks SET cover_key='stale-key', cover_scan_version=1 WHERE id=?",
      [track.id],
    );
    final clearRunner = EnrichRunner.ranged(
      fixture.db,
      provider,
      cache,
      decode: (paths) async => {for (final p in paths) p: TagRead(path: p)},
      extract: (_, {required sidecars}) async => null,
    );
    expect(await clearRunner.run(uid, CancelToken()), 1);
    final cleared = (await rows()).single;
    expect(cleared.coverKey, isNull);
    expect(cleared.coverScanVersion, cloudCoverVersion);
  });

  test('gone saved remote row stamps cover version once and leaves pending at zero', () async {
    await fixture.repo.removeLibraryFolder(uid, 'a');
    final source = await (fixture.db.select(
      fixture.db.sources,
    )..where((s) => s.uid.equals(uid))).getSingle();
    final goneId = await addTrack(
      fixture.db,
      source.id,
      locator: 'x/gone-song.flac',
      status: TrackStatus.remote,
    );
    await fixture.db.customStatement(
      "UPDATE tracks SET in_library=1, size_bytes=100000, tags_version=?, cover_key='old-key', cover_scan_version=1 WHERE id=?",
      [cloudTagsVersion, goneId],
    );
    expect(await pendingTracks(fixture.db, source.id), hasLength(1));

    calls.clear();
    await enrich().run(uid, CancelToken());
    await enrich().run(uid, CancelToken());

    final gets = calls.where((c) => c.endsWith(' x/gone-song.flac')).toList();
    expect(gets, hasLength(1));
    final updated = (await rows()).singleWhere((t) => t.id == goneId);
    expect(updated.coverKey, 'old-key');
    expect(updated.coverScanVersion, cloudCoverVersion);
    expect(await pendingTracks(fixture.db, source.id), isEmpty);

    // Controller sees pending == 0 and reports noLibraryFolders cleanly.
    final container = ProviderContainer(
      overrides: [
        appDatabaseProvider.overrideWithValue(fixture.db),
        appPathsProvider.overrideWithValue(TestAppPaths.single(cache)),
        settingsStoreProvider.overrideWithValue(MemorySettingsStore()),
        cloudServicesProvider.overrideWithValue((
          connections: testCloudConnections((kind, request) => provider),
          decode: (locator, _) async => TagRead(path: locator),
          saveCover: (_) async => 'unused',
          metered: () => false,
        )),
      ],
    );
    addTearDown(container.dispose);
    final controller = container.read(cloudSyncProvider);
    await controller.whenIdle();
    await controller.trigger(uid);
    expect(controller.status(uid).phase, SyncPhase.noLibraryFolders);
    expect(controller.status(uid).pending, isNull);

    // Transient server errors (502) still leave saved remote rows pending.
    failures.add('x/retry-song.flac');
    final retryId = await addTrack(
      fixture.db,
      source.id,
      locator: 'x/retry-song.flac',
      status: TrackStatus.remote,
    );
    await fixture.db.customStatement(
      "UPDATE tracks SET in_library=1, size_bytes=100000, tags_version=?, cover_key='old-key', cover_scan_version=1 WHERE id=?",
      [cloudTagsVersion, retryId],
    );
    await enrich().run(uid, CancelToken());
    final retried = (await rows()).singleWhere((t) => t.id == retryId);
    expect(retried.coverScanVersion, 1);
    expect(await pendingTracks(fixture.db, source.id), hasLength(1));
  });

  for (final noArtFirst in [false, true]) {
    test(
      'compilation song without embedded art uses folder sidecar regardless of read order (${noArtFirst ? "no-art first" : "embedded first"})',
      () async {
        Uint8List flacWithPicture(int picLen, int fillByte, String mime) {
          final data = Uint8List(150000)
            ..setAll(0, [
              ...'fLaC'.codeUnits,
              134, // last block + PICTURE (type 6)
              (picLen >> 16) & 0xFF,
              (picLen >> 8) & 0xFF,
              picLen & 0xFF,
              0, 0, 0, 3, // front cover
              0, 0, 0, mime.length, ...mime.codeUnits,
            ])
            ..fillRange(16 + mime.length, 8 + picLen, fillByte);
          return data;
        }

        final plainFlac = Uint8List(150000)
          ..setAll(0, [...'fLaC'.codeUnits, 128, 0, 0, 34]);
        final blobs = <String, Uint8List>{
          if (noArtFirst) 'a/t5.flac': plainFlac,
          'a/t1.flac': flacWithPicture(60000, 0x11, 'image/jpeg'),
          'a/t2.flac': flacWithPicture(80000, 0x22, 'image/png'),
          'a/t3.flac': flacWithPicture(80000, 0x22, 'image/png'),
          'a/t4.flac': flacWithPicture(60000, 0x33, 'image/png'),
          if (!noArtFirst) 'a/t5.flac': plainFlac,
          'a/t6.flac': plainFlac,
        };
        final gapRequests = <String>[];
        var sidecarFetches = 0;
        final compProvider = WebDavProvider(
          await serve(addTearDown, (req) async {
            await req.drain<void>();
            final key = req.uri.path.substring(5);
            final depth = req.headers.value('depth');
            final res = req.response;
            if (depth != null) {
              res.statusCode = 207;
              final prefix = key.isEmpty ? '' : '$key/';
              final xml = StringBuffer(item(prefix, etag: 'r1'));
              if (depth != '0') {
                if (key == '') {
                  xml.write(item('sample.flac'));
                } else if (key == 'a') {
                  for (final e in blobs.entries) {
                    xml.write(
                      item(
                        e.key,
                        etag: 'e-${e.key}',
                        extra:
                            '<getcontentlength>${e.value.length}</getcontentlength>',
                      ),
                    );
                  }
                  xml.write(
                    item(
                      'a/cover.jpg',
                      etag: 'e-cover',
                      extra: '<getcontentlength>4</getcontentlength>',
                    ),
                  );
                }
              }
              res.write(multi(xml.toString()));
            } else if (key == 'a/cover.jpg') {
              sidecarFetches++;
              res.add([0xFF, 0xD8, 0xFF, 0xD9]);
            } else {
              final header = req.headers.value('range')!;
              final ends = header
                  .substring(6)
                  .split('-')
                  .map(int.parse)
                  .toList();
              if (ends.first > 0) gapRequests.add('$key:$header');
              final blob = blobs[key] ?? plainFlac;
              res.statusCode = 206;
              res.headers.set(
                'content-range',
                'bytes ${ends.first}-${ends.last}/${blob.length}',
              );
              res.add(blob.sublist(ends.first, ends.last + 1));
            }
            await res.close();
          }),
        );

        await ListingRunner(fixture.db, compProvider).run(uid, CancelToken());
        var extractCalls = 0;
        final runner = EnrichRunner.ranged(
          fixture.db,
          compProvider,
          cache,
          decode: (paths) async => {
            for (final p in paths)
              p: TagRead(
                path: p,
                fields: const TagFields(title: 'Track'),
              ),
          },
          extract: (path, {required sidecars}) async {
            extractCalls++;
            if (sidecars) {
              return File('${File(path).parent.path}/cover.jpg').existsSync()
                  ? 'sidecar-art'
                  : null;
            }
            final data = await File(path).readAsBytes();
            final marker = data[40000];
            return 'art-${marker.toRadixString(16)}';
          },
        );
        expect(await runner.run(uid, CancelToken()), 6);

        final byLocator = {for (final t in await rows()) t.locator: t};
        expect(byLocator['a/t1.flac']!.coverKey, 'art-11');
        expect(byLocator['a/t2.flac']!.coverKey, 'art-22');
        expect(byLocator['a/t3.flac']!.coverKey, 'art-22');
        expect(byLocator['a/t4.flac']!.coverKey, 'art-33');
        expect(byLocator['a/t5.flac']!.coverKey, 'sidecar-art');
        expect(byLocator['a/t6.flac']!.coverKey, 'sidecar-art');
        expect(sidecarFetches, 1);
        expect(extractCalls, 4);
        expect(gapRequests, [
          'a/t1.flac:bytes=32768-60007',
          'a/t2.flac:bytes=32768-80007',
          'a/t4.flac:bytes=32768-60007',
        ]);
      },
    );
  }
}

class _FakeCoverMaker implements CoverMaker {
  const _FakeCoverMaker({required this.key, this.colors});
  final String key;
  final media.CoverColors? colors;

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
