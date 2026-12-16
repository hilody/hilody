import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/storage/data/webdav/webdav_caps_probe.dart';
import 'package:hilody/src/storage/domain/cloud/scan_capabilities.dart';
import 'package:hilody/src/storage/domain/cloud/source_error.dart';

import 'server.dart';

void main() {
  for (final server in ['nextcloud', 'rclone', 'apache', 'nginx']) {
    test(
      'measures $server features from responses and requests only needed properties',
      () async {
        final tree = server == 'nextcloud',
            compressed = server == 'rclone',
            etag = server != 'nginx';
        final depths = <String>[];
        final client = await serve((req) async {
          final res = req.response;
          expect(
            req.headers.value('authorization'),
            'Basic ${base64.encode(utf8.encode("demo:pass"))}',
          );
          if (req.method == 'GET') {
            expect(req.headers.value('range'), 'bytes=0-0');
            expect(req.headers.value('accept-encoding'), 'identity');
            res.statusCode = etag ? 206 : 200;
            res.write('a');
          } else {
            expect(req.headers.value('accept-encoding'), 'gzip');
            final depth = req.headers.value('depth')!;
            depths.add(depth);
            final body = await utf8.decoder.bind(req).join();
            expect(body.contains('<oc:fileid/>'), tree || depth == '0');
            expect(
              body.contains('<nc:contained-folder-count/>'),
              tree || depth == '0',
            );
            expect(
              body,
              contains(
                '<d:getetag/><d:getlastmodified/><d:getcontentlength/><d:resourcetype/>',
              ),
            );
            if (depth == 'infinity' && !tree && !compressed) {
              res.statusCode = 403;
            } else {
              res.statusCode = 207;
              final root = item(
                '',
                extra: tree
                    ? '<fileid>123</fileid><contained-folder-count>1</contained-folder-count>'
                    : '',
              );
              final xml = multi(
                root +
                    (depth == '0'
                        ? ''
                        : item('t.mp3', etag: etag ? 'rev' : '')),
              );
              if (compressed) {
                res.headers.set('content-encoding', 'gzip');
                res.add(gzip.encode(utf8.encode(xml)));
              } else {
                res.write(xml);
              }
            }
          }
          await res.close();
        });
        final caps = await measureDav(client, CancelToken());
        expect(depths, ['0', 'infinity', if (!tree && !compressed) '1']);
        expect(
          caps.changeSignal,
          tree ? ChangeSignal.treeEtag : ChangeSignal.none,
        );
        expect(caps.childCounts, tree);
        expect(caps.gzip, compressed);
        expect(caps.rangeReads, etag);
        expect(
          caps.moveKey,
          tree
              ? MoveKey.fileId
              : etag
              ? MoveKey.sizeEtag
              : MoveKey.none,
        );
        expect(
          caps.listingMode,
          tree || compressed
              ? ListingMode.propfindInfinity
              : ListingMode.propfindDepth1,
        );
      },
    );
  }
  test('stalled PROPFIND and range release the only scan slot', () async {
    var calls = 0;
    final client = await serve((req) async {
      await req.drain<void>();
      final res = req.response;
      res.statusCode = req.method == 'GET' ? 206 : 207;
      res.bufferOutput = false;
      if (++calls <= 2) {
        res.write('<multistatus>');
        await res.flush();
      } else {
        res.write(multi(item('')));
        await res.close();
      }
    }, idle: const Duration(milliseconds: 80));
    final timeout = throwsA(
      isA<SourceError>().having((e) => e.kind, 'kind', SourceErrorKind.timeout),
    );
    final cancel = CancelToken();
    await expectLater(client.propfind('', '1', cancel).drain<void>(), timeout);
    final range = await client.get('a', cancel, range: 'bytes=0-1');
    await expectLater(range.body.drain<void>(), timeout);
    expect((await client.propfind('', '0', cancel).single).folder, true);
  }, timeout: const Timeout(Duration(seconds: 5)));
}
