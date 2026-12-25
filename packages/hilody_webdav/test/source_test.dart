import 'dart:io';
import 'dart:math' show min;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_source_api/testing.dart';
import 'package:hilody_webdav/src/browse/webdav_folder_browse.dart';
import 'package:hilody_webdav/src/testing/server.dart';
import 'package:hilody_webdav/src/webdav_provider.dart';
import 'package:hilody_webdav/src/webdav_source.dart';

const _bytes = [1, 2, 3, 4, 5, 6, 7, 8];
const _source = WebDavSource();

void main() {
  test('describes a folder source', () {
    final traits = _source.traits;
    expect(_source.kind, 'webdav');
    expect(traits.browseView, CloudBrowseView.folder);
    expect(traits.savesCollections, isFalse);
    expect(traits.scansIntoLibrary, isTrue);
    expect(traits.hasFileNames, isTrue);
    expect(traits.refreshesSongs, isFalse);
    expect(
      _source.normalizeRoot('HTTP://Nas.local:80/').fold((v) => v, (e) => ''),
      'http://nas.local',
    );
  });

  test('normalizes a typed address and refuses one with a password', () {
    final root = _source
        .normalizeRoot(' HTTPS://Example.COM:443/dav ')
        .fold((v) => v, (e) => e.name);
    expect(root, 'https://example.com/dav');
    expect(
      _source.normalizeRoot('https://u:pw@example.com/'),
      isA<Err<String, SourceAddressError>>(),
    );
  });

  test('browses only its own provider', () {
    final http = SourceHttpClient();
    addTearDown(http.close);
    final request = CloudOpenRequest(
      http: http,
      root: 'https://example.test',
      user: 'u',
      password: 'p',
    );
    final provider = _source.open(request);
    expect(
      _source.browse(provider, 'uid'),
      isA<WebDavFolderBrowse>().having(
        (b) => b.accountUid,
        'accountUid',
        'uid',
      ),
    );
    expect(_source.browse(FakeScanProvider(files: const {}), 'uid'), isNull);
    expect(() => _source.browse(provider, ''), throwsArgumentError);
  });

  for (final honoured in [true, false]) {
    test('openRange keeps the contract, range honoured: $honoured', () async {
      var ranges = 0;
      final client = await serve(addTearDown, (r) async {
        r.response.headers.contentType = ContentType('audio', 'mpeg');
        final range = RegExp(r'^bytes=(\d+)-(\d*)$')
            .firstMatch(r.headers.value('range') ?? '');
        if (range != null) ranges++;
        if (range == null || !honoured) {
          r.response.add(_bytes);
        } else if (int.parse(range[1]!) >= _bytes.length) {
          r.response.statusCode = 416;
        } else {
          final start = int.parse(range[1]!);
          final last = _bytes.length - 1;
          final end = min(int.tryParse(range[2]!) ?? last, last);
          r.response.statusCode = 206;
          r.response.headers.set(
            'content-range',
            'bytes $start-$end/${_bytes.length}',
          );
          r.response.add(_bytes.sublist(start, end + 1));
        }
        await r.response.close();
      });
      await checkOpenRange(WebDavProvider(client), 'song.mp3', _bytes);
      expect(ranges, 5);
    });
  }
}
