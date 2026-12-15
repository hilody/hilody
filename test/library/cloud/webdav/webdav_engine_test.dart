import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/database/database.dart';
import 'package:kanaru/src/database/state/database_providers.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/library/data/cloud/enrich_runner.dart';
import 'package:kanaru/src/library/data/cloud/listing_runner.dart';
import 'package:kanaru/src/library/domain/cloud/cloud_versions.dart';
import 'package:kanaru/src/library/domain/scan/tag_read.dart';
import 'package:kanaru/src/library/state/cloud/cloud_accounts_providers.dart';
import 'package:kanaru/src/platform/state/platform_providers.dart';
import 'package:kanaru/src/storage/data/webdav/webdav_provider.dart';

import '../../../storage/webdav/server.dart';
import '../../../support/test_app_paths.dart';
import '../fixture.dart';

void main() {
  late Fixture fixture;
  late String uid;
  late Directory cache;
  late WebDavProvider provider;
  final calls = <String>[];
  final files = <String, String>{};
  final gone = <String>{};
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
  EnrichRunner enrich() => EnrichRunner.webDav(
    fixture.db,
    provider,
    cache,
    decode: (paths) async {
      decodes++;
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
    tree = false;
    revision = 'first';
    range = true;
    extracts = decodes = 0;
    files.clear();
    failures.clear();
    gone.clear();
    calls.clear();
    provider = WebDavProvider(
      await serve((req) async {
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
            res.write(multi(xml.toString()));
          }
        } else if (key.endsWith('.jpg')) {
          calls.add('cover $key');
          res.add([1, 2, 3]);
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
            factory: fixture.repo.factory,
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
}
