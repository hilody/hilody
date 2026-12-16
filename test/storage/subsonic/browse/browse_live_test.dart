import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';
import 'package:kanaru/src/foundation/result.dart';
import 'package:kanaru/src/storage/data/net/source_http_client.dart';
import 'package:kanaru/src/storage/data/subsonic/browse/subsonic_library_browse.dart';
import 'package:kanaru/src/storage/domain/cloud/source_error.dart';
import 'package:kanaru/src/storage/domain/net/source_address.dart';
import 'package:kanaru/src/storage/state/subsonic_provider_factory.dart';

T _ok<T>(Result<T, SourceError> result) => result.fold(
  (v) => v,
  (e) => fail('Unexpected ${e.kind} (${e.statusCode})'),
);

// Live smoke test against local Navidrome and gonic servers.
// Set SUBSONIC_LOCAL=1 and {NAVIDROME,GONIC}_{URL,USER,PASSWORD}.
void main() {
  final env = Platform.environment;
  if (env['SUBSONIC_LOCAL'] != '1') {
    test('local Subsonic browse', () {}, skip: 'Set SUBSONIC_LOCAL=1');
    return;
  }

  for (final server in ['NAVIDROME', 'GONIC']) {
    group(server, () {
      final http = SourceHttpClient();
      final cancel = CancelToken();
      late SubsonicLibraryBrowse browse;

      setUpAll(() async {
        addTearDown(http.close);
        final provider = createSubsonicProvider(
          client: http,
          address: SourceAddress.parse(env['${server}_URL']!)
              .fold((v) => v, (e) => throw e),
          username: env['${server}_USER']!,
          password: env['${server}_PASSWORD']!,
        );
        _ok(await provider.connect(cancel: cancel));
        browse = SubsonicLibraryBrowse(provider, accountUid: server);
      });

      test('albums, artists, playlists, album detail, and search', () async {
        final albums = _ok(await browse.albums(cancel: cancel));
        expect(albums.items, isNotEmpty);
        final firstAlbum = albums.items.first;
        expect(firstAlbum.id, isNotEmpty);
        expect(firstAlbum.title, isNotEmpty);

        final artists = _ok(await browse.artists(cancel: cancel));
        expect(artists.items, isNotEmpty);
        expect(artists.nextPageToken, isNull);

        final playlists = _ok(await browse.playlists(cancel: cancel));
        expect(playlists.nextPageToken, isNull);

        final detail = _ok(await browse.album(firstAlbum.id, cancel: cancel));
        expect(detail.album.id, firstAlbum.id);
        expect(detail.songs, isNotEmpty);
        expect(detail.songs.first.locator, isNotEmpty);
        expect(detail.songs.first.serverTags?.title, isNotEmpty);

        // Navidrome's full-text search ignores short tokens such as "1".
        final query = albums.items
            .expand((a) => a.title.split(' '))
            .firstWhere((w) => w.length >= 3, orElse: () => firstAlbum.title);
        final search = _ok(await browse.search(query, cancel: cancel));
        expect(
          search.songs.items.isNotEmpty ||
              search.albums.items.isNotEmpty ||
              search.artists.items.isNotEmpty,
          isTrue,
        );
      });
    });
  }
}
