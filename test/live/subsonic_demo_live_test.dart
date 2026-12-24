import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_client.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_provider.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_source.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';

void main() {
  test('Navidrome demo accepts login, song lookup and byte range', () async {
    final http = SourceHttpClient();
    addTearDown(http.close);
    final cancel = CancelToken();
    final provider = const SubsonicSource().open(
      CloudOpenRequest(
        http: http,
        root: SourceAddress.parse('https://demo.navidrome.org')
            .fold((v) => v, (e) => throw e)
            .toString(),
        user: 'demo',
        password: 'demo',
      ),
    ) as SubsonicProvider;
    expect(await provider.connect(cancel: cancel), isA<Ok>());
    final result = await provider.client.api(
      'getRandomSongs',
      args: {'size': '1'},
      cancel: cancel,
    );
    if (result case {'randomSongs': {'song': [{'id': String id}, ...]}}) {
      expect((await provider.client.getSong(id, cancel))['id'], id);
      final stream = (await provider.openRange(
        id,
        start: 0,
        endInclusive: 63,
        cancel: cancel,
      )).fold((v) => v, (e) => throw e);
      try {
        expect(stream.status, 206);
        expect(await stream.body.expand((b) => b).take(65).length, 64);
      } finally {
        stream.close();
      }
    } else {
      fail('No demo song available');
    }
  }, skip: Platform.environment['LIVE'] != '1');
}
