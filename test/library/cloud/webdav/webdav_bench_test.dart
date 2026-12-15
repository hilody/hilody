import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/library/data/cloud/enrich_runner.dart';
import 'package:kanaru/src/library/data/cloud/listing_runner.dart';
import 'package:kanaru/src/library/domain/cloud/cloud_versions.dart';
import 'package:kanaru/src/library/domain/scan/tag_read.dart';
import 'package:kanaru/src/storage/data/webdav/webdav_provider.dart';

import '../../../storage/webdav/server.dart';
import '../fixture.dart';

void main() {
  test(
    'WebDAV engine lists and enriches 100k FLAC files',
    () async {
      const count = 100000;
      final fixture = Fixture();
      final db = fixture.db;
      addTearDown(db.close);
      final cache = await Directory.systemTemp.createTemp('dav100k-');
      addTearDown(() => cache.delete(recursive: true));
      final uid = await fixture.add();
      await fixture.repo.addLibraryFolder(uid, 'music');
      var bytes = 0, ranges = 0, covers = 0, batches = 0, xmlBytes = 0;
      final audio = Uint8List(32768)
        ..setAll(0, [...'fLaC'.codeUnits, 128, 0, 0, 34]);
      final provider = WebDavProvider(
        await serve(
          (req) async {
            await req.drain<void>();
            final res = req.response;
            final depth = req.headers.value('depth');
            if (depth != null) {
              res.statusCode = 207;
              if (req.uri.path == '/dav/') {
                res.write(
                  multi(item('') + (depth == '0' ? '' : item('test.flac'))),
                );
              } else if (depth == '0') {
                res.write(multi(item('music/')));
              } else {
                void send(String text) {
                  xmlBytes += text.length;
                  res.write(text);
                }

                send('<multistatus>${item("music/")}');
                for (var i = 0; i < count; i++) {
                  send(
                    item(
                      'music/album${i ~/ 20}/$i.flac',
                      etag: 't$i',
                      extra: '<getcontentlength>8388608</getcontentlength>',
                    ),
                  );
                  if (i % 20 == 0) {
                    send(item('music/album${i ~/ 20}/cover.jpg', etag: 'c$i'));
                    send(item('music/album${i ~/ 20}/$i.lrc', etag: 'l$i'));
                  }
                  if (i % 512 == 0) await res.flush();
                }
                send('</multistatus>');
              }
            } else if (req.uri.path.endsWith('/cover.jpg')) {
              res.add([1, 2, 3]);
            } else {
              res.statusCode = 206;
              if (req.uri.path == '/dav/test.flac') {
                res.add([1]);
              } else {
                ranges++;
                bytes += audio.length;
                res.headers.set('content-range', 'bytes 0-32767/8388608');
                res.add(audio);
              }
            }
            await res.close();
          },
          idle: const Duration(seconds: 60),
          scanSlots: 4,
        ),
      );
      final clock = Stopwatch()..start();
      final listed = await ListingRunner(db, provider).run(uid, CancelToken());
      final listingMs = clock.elapsedMilliseconds;
      expect(listed, count);
      stdout.writeln(
        'WebDAV listed=$listed xmlBytes=$xmlBytes listingMs=$listingMs',
      );
      final details = await db
          .customSelect(
            'SELECT count(cover_src) AS art,count(lrc_locator) AS lyrics FROM track_details',
          )
          .getSingle();
      expect(details.read<int>('art'), count);
      expect(details.read<int>('lyrics'), 5000);
      if (const bool.fromEnvironment('WEBDAV_LIST_ONLY')) return;
      clock.reset();
      final enriched =
          await EnrichRunner.webDav(
            db,
            provider,
            cache,
            decode: (paths) async {
              batches++;
              return {
                for (final p in paths)
                  p: TagRead(
                    path: p,
                    fields: const TagFields(title: 'Tagged'),
                  ),
              };
            },
            extract: (p, {required sidecars}) async {
              covers++;
              return null;
            },
          ).run(
            uid,
            CancelToken(),
            progress: (n) {
              if (n % 20000 == 0) {
                stdout.writeln(
                  'WebDAV enriched=$n ms=${clock.elapsedMilliseconds}',
                );
              }
            },
          );
      final enrichMs = clock.elapsedMilliseconds;
      final actual = await db
          .customSelect(
            "SELECT count(*) AS n FROM tracks WHERE title='Tagged' AND tags_version=$cloudTagsVersion AND cover_scan_version=$cloudCoverVersion",
          )
          .getSingle();
      expect(actual.read<int>('n'), count);
      expect(enriched, count);
      expect(covers, 5000);
      expect(batches, 6250);
      expect(ranges, count);
      expect(cache.listSync(recursive: true).whereType<File>(), isEmpty);
      stdout.writeln(
        'WebDAV enriched=$enriched ranges=$ranges bytes=$bytes batches=$batches covers=$covers enrichMs=$enrichMs rss=${ProcessInfo.maxRss}',
      );
    },
    skip: !const bool.fromEnvironment('WEBDAV_BENCH'),
    timeout: const Timeout(Duration(minutes: 30)),
  );
}
