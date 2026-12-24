import 'dart:io';
import 'dart:math' show min;

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/storage/data/subsonic/browse/subsonic_library_browse.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_source.dart';
import 'package:hilody/src/storage/data/webdav/webdav_source.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/testing.dart';

import 'server.dart';

const _bytes = [1, 2, 3, 4, 5, 6, 7, 8];
const _source = SubsonicSource();

void main() {
  StorageProvider open(Server s) => _source.open(
    CloudOpenRequest(
      http: s.http,
      root: s.address.toString(),
      user: 'u',
      password: 'p',
    ),
  );

  test('describes a library source', () {
    final traits = _source.traits;
    expect(_source.kind, 'subsonic');
    expect(traits.browseView, CloudBrowseView.library);
    expect(traits.savesCollections, isTrue);
    expect(traits.scansIntoLibrary, isFalse);
    expect(traits.hasFileNames, isFalse);
    expect(traits.refreshesSongs, isTrue);
    expect(
      _source.normalizeRoot('HTTP://Nas.local:80/').fold((v) => v, (e) => ''),
      'http://nas.local',
    );
  });

  test('browses only its own provider', () async {
    final s = Server();
    await s.start((r) => fail('Unexpected network request'));
    final provider = open(s);
    expect(
      _source.browse(provider, 'uid'),
      isA<SubsonicLibraryBrowse>().having(
        (b) => b.accountUid,
        'accountUid',
        'uid',
      ),
    );
    final other = const WebDavSource().open(
      CloudOpenRequest(
        http: s.http,
        root: s.address.toString(),
        user: 'u',
        password: 'p',
      ),
    );
    expect(_source.browse(other, 'uid'), isNull);
    expect(() => _source.browse(provider, ''), throwsArgumentError);
  });

  for (final honoured in [true, false]) {
    test('openRange keeps the contract, range honoured: $honoured', () async {
      final s = Server();
      var ranges = 0;
      await s.start((r) {
        r.response.headers.contentType = ContentType('audio', 'mpeg');
        final range = RegExp(r'^bytes=(\d+)-(\d*)$')
            .firstMatch(r.headers.value('range') ?? '');
        if (range != null) ranges++;
        if (range == null || !honoured) {
          r.response.add(_bytes);
          return;
        }
        final start = int.parse(range[1]!);
        final last = _bytes.length - 1;
        final end = min(int.tryParse(range[2]!) ?? last, last);
        if (start >= _bytes.length) {
          r.response.statusCode = 416;
          return;
        }
        r.response.statusCode = 206;
        r.response.headers.set(
          'content-range',
          'bytes $start-$end/${_bytes.length}',
        );
        r.response.add(_bytes.sublist(start, end + 1));
      });
      await checkOpenRange(open(s), 'song', _bytes);
      expect(ranges, 5);
    });
  }
}
