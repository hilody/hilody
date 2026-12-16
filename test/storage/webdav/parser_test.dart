import 'dart:io';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/storage/data/webdav/propfind_parser.dart';

void main() {
  final root = Uri.parse('http://localhost');
  for (final server in ['apache', 'rclone', 'nginx', 'nextcloud']) {
    test('parse $server multistatus across chunks', () async {
      final f = Directory('test/fixtures/webdav')
          .listSync()
          .whereType<File>()
          .firstWhere(
            (f) =>
                f.path.contains('/$server') &&
                !f.path.contains('infinity') &&
                !f.path.contains('counts'),
          );
      final items = await parsePropfind(
        Stream.fromIterable(f.readAsBytesSync().map((b) => [b])),
        root,
      ).toList();
      expect(items.first.folder, true);
      if (server == 'nextcloud') {
        expect(items.first.folderCount, 1);
        expect(items.last.entry.fileId, '85');
        expect(items.last.fileCount, isNull);
        expect(items.last.entry.etag, '37538d956579c40b26d873e9f63e861f');
      } else {
        expect(items.first.key, 'Ed Sheeran/Divide 0');
        expect(items.last.entry.etag, server == 'nginx' ? isNull : isNotNull);
      }
    });
  }
  test('refuses truncated and unsafe documents', () async {
    final f = File('test/fixtures/webdav/nextcloud-propfind-infinity-head.xml');
    for (final xml in [
      f.readAsStringSync(),
      '<!DOCTYPE multistatus><multistatus/>',
      '<multistatus></other>',
    ]) {
      await expectLater(
        parsePropfind(Stream.value(utf8.encode(xml)), root).drain<void>(),
        throwsA(invalidDav),
      );
    }
  });

  test('keeps distinct Unicode sequences and drops foreign paths', () async {
    const hrefs = [
      '/a/%C3%A9',
      '/a/e%CC%81',
      '/a/a&amp;b',
      '/a/Tom&amp;amp;Jerry',
      'http://other/a/x',
      'http://localhost:8080/a/x',
      '/ab/out',
      'https://other/a/x',
      '/a/%2F',
    ];
    final xml =
        '<multistatus>${hrefs.map((h) => "<response><href>$h</href><propstat><prop><resourcetype/></prop><status>HTTP/1.1 200 OK</status></propstat></response>").join()}</multistatus>';
    final items = await parsePropfind(
      Stream.value(utf8.encode(xml)),
      root.resolve('/a'),
    ).toList();
    expect(items.map((i) => i.key), ['é', 'e\u0301', 'a&b', 'Tom&amp;Jerry']);
  });
}
