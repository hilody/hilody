import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/storage/data/net/source_http_client.dart';
import 'package:kanaru/src/storage/data/subsonic/subsonic_client.dart';
import 'package:kanaru/src/storage/domain/net/source_address.dart';
import 'package:kanaru/src/storage/state/subsonic_provider_factory.dart';

void main() {
  test('Navidrome demo accepts login, song lookup and byte range', () async {
    final http = SourceHttpClient();
    addTearDown(http.close);
    final cancel = CancelToken();
    final provider = createSubsonicProvider(
      client: http,
      address: SourceAddress.parse('https://demo.navidrome.org')
          .fold((v) => v, (e) => throw e),
      username: 'demo',
      password: 'demo',
    );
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
