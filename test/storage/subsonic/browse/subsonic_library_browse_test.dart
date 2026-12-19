import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/storage/data/net/host_limiter.dart';
import 'package:hilody/src/storage/data/net/source_http_client.dart';
import 'package:hilody/src/storage/data/subsonic/browse/subsonic_library_browse.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_client.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_fingerprint.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_provider.dart';
import 'package:hilody/src/storage/domain/cloud/browse/folder_cloud_browse.dart';
import 'package:hilody/src/storage/domain/cloud/browse/library_cloud_browse.dart';
import 'package:hilody/src/storage/domain/cloud/source_error.dart';
import 'package:hilody/src/storage/domain/net/source_address.dart';
import 'package:hilody/src/storage/domain/net/source_http_types.dart';
import 'package:hilody/src/storage/domain/net/source_net_error.dart';
import 'package:hilody/src/storage/domain/net/source_priority.dart';
import 'package:logging/logging.dart';

import '../server.dart';
import 'fake_cloud_browse.dart';

T _ok<T>(Result<T, SourceError> result) => result.fold(
  (v) => v,
  (e) => fail('Unexpected error: ${e.kind} (${e.statusCode})'),
);

SourceError _err<T>(Result<T, SourceError> result) =>
    result.fold((v) => fail('Expected error, got $v'), (e) => e);

Map<String, Object?> _fixtureResponse(String name) {
  final file = File('test/storage/subsonic/browse/fixtures/$name');
  final decoded = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
  return (decoded['response'] as Map).cast<String, Object?>();
}

final class _RecordingHttp extends Fake implements SourceHttpClient {
  final requests = <SourceRequest>[];
  late SourceResponse Function(SourceRequest) handler;

  @override
  ({Duration remaining, int? statusCode})? rateLimitOf(Uri url) => null;

  @override
  void Function() listenRateLimit(Uri url, void Function() onRateLimited) =>
      () {};

  @override
  Future<Result<SourceResponse, SourceNetError>> send(
    SourceRequest request, {
    CancelToken? cancel,
    Duration? deadline,
    int? maxBytes,
    bool deadlineIncludesQueue = false,
  }) async {
    requests.add(request);
    return Ok(handler(request));
  }
}

void main() {
  late Server s;
  late CancelToken cancel;

  setUp(() {
    s = Server();
    cancel = CancelToken();
  });

  test('capability checks distinguish library, folder, and dual fakes', () {
    final fake = FakeCloudBrowse();
    expect(fake, isA<FolderCloudBrowse>());
    expect(fake, isA<LibraryCloudBrowse>());

    final http = _RecordingHttp();
    final address =
        (SourceAddress.parse('http://127.0.0.1:4533') as Ok).value
            as SourceAddress;
    final browse = SubsonicLibraryBrowse(
      SubsonicProvider(SubsonicClient.login(http, address, 'u', 'p')),
    );
    expect(browse, isA<LibraryCloudBrowse>());
    expect(browse, isNot(isA<FolderCloudBrowse>()));
  });

  test(
    'album list pagination round trips 50-item pages and stops under 50',
    () async {
      await s.start((r) {
        final offset = int.parse(r.uri.queryParameters['offset'] ?? '0');
        final count = offset == 0 ? 50 : 12;
        respond(
          r,
          data: {
            'albumList2': {
              'album': [
                for (var i = 0; i < count; i++)
                  {
                    'id': 'al-${offset + i}',
                    'name': 'Album ${offset + i}',
                    'artist': 'Artist',
                    'songCount': 3,
                  },
              ],
            },
          },
        );
      });

      final browse = SubsonicLibraryBrowse(
        SubsonicProvider(s.client),
        accountUid: 'acc-1',
      );
      final page1 = _ok(await browse.albums(cancel: cancel));
      expect(page1.items.length, 50);
      expect(page1.items.first.accountUid, 'acc-1');
      expect(page1.nextPageToken, isNotNull);
      expect(s.params.first['type'], 'alphabeticalByName');
      expect(s.params.first['size'], '50');
      expect(s.params.first['offset'], '0');

      final page2 = _ok(
        await browse.albums(pageToken: page1.nextPageToken, cancel: cancel),
      );
      expect(page2.items.length, 12);
      expect(page2.items.first.id, 'al-50');
      expect(page2.nextPageToken, isNull);
      expect(s.params.last['offset'], '50');
      expect(s.params.last['size'], '50');

      final bad = _err(
        await browse.albums(pageToken: 'not-a-valid-token!!!', cancel: cancel),
      );
      expect(bad.kind, SourceErrorKind.protocol);
    },
  );

  for (final server in ['navidrome', 'gonic']) {
    group('$server fixtures', () {
      test('newest and alphabetical album lists parse cards', () async {
        await s.start((r) {
          final type = r.uri.queryParameters['type'];
          final file = type == 'newest'
              ? '$server-albumList2-newest-50.json'
              : '$server-albumList2-alpha-50.json';
          respond(r, data: _fixtureResponse(file));
        });
        final browse = SubsonicLibraryBrowse(
          SubsonicProvider(s.client),
          accountUid: server,
        );

        final newest = _ok(await browse.newest(cancel: cancel));
        expect(newest.items.length, 3);
        expect(newest.nextPageToken, isNull);
        expect(newest.items.first.title, 'NewDrop');
        expect(newest.items.first.artist, 'Queen');
        expect(newest.items.first.songCount, 20);
        expect(newest.items.first.coverRef, isNull);
        expect(newest.items[1].year, 2017);
        expect(s.params.first['type'], 'newest');

        final alpha = _ok(await browse.albums(cancel: cancel));
        expect(alpha.items, isNotEmpty);
        expect(alpha.nextPageToken, isNull);
        expect(s.params.last['type'], 'alphabeticalByName');
      });

      test(
        'artists and playlists return single page with null token',
        () async {
          await s.start((r) {
            if (r.uri.path.endsWith('getArtists.view')) {
              respond(r, data: _fixtureResponse('$server-artists.json'));
            } else {
              respond(r, data: _fixtureResponse('$server-playlists.json'));
            }
          });
          final browse = SubsonicLibraryBrowse(
            SubsonicProvider(s.client),
            accountUid: server,
          );

          final artists = _ok(await browse.artists(cancel: cancel));
          expect(artists.items.length, 9);
          expect(artists.nextPageToken, isNull);
          expect(artists.items.first.name, 'Adele');
          expect(
            artists.items.first.albumCount,
            server == 'navidrome' ? 20 : 10,
          );
          if (server == 'navidrome') {
            expect(artists.items.first.coverRef, isNotNull);
            expect(artists.items[1].coverRef, isNull);
          } else {
            expect(artists.items.first.coverRef, isNull);
          }

          final playlists = _ok(await browse.playlists(cancel: cancel));
          expect(playlists.items.length, 1);
          expect(playlists.nextPageToken, isNull);
          expect(playlists.items.first.name, 'Roadtrip');
          expect(playlists.items.first.coverRef, isNull);
        },
      );

      test(
        'album, artist, and playlist details parse headers and children',
        () async {
          await s.start((r) {
            if (r.uri.path.endsWith('getAlbum.view')) {
              respond(r, data: _fixtureResponse('$server-album.json'));
            } else if (r.uri.path.endsWith('getArtist.view')) {
              respond(r, data: _fixtureResponse('$server-artist.json'));
            } else {
              respond(r, data: _fixtureResponse('$server-playlist.json'));
            }
          });
          final browse = SubsonicLibraryBrowse(
            SubsonicProvider(s.client),
            accountUid: server,
          );

          final albumRaw =
              (_fixtureResponse('$server-album.json')['album']
                  as Map<String, dynamic>);
          final firstRawSong =
              (albumRaw['song'] as List).first as Map<String, dynamic>;

          final album = _ok(await browse.album('id-1', cancel: cancel));
          expect(album.album.title, 'Divide 0');
          expect(album.album.artist, 'Ed Sheeran');
          expect(album.album.artistId, albumRaw['artistId']);
          expect(album.album.year, 2017);
          expect(album.songs.length, 3);
          expect(album.songs.first.relPath, '');
          expect(album.songs.first.accountUid, server);
          expect(album.songs.first.sizeBytes, greaterThan(0));
          expect(album.songs.first.revision, subsonicFingerprint(firstRawSong));
          expect(album.songs.first.serverTags, isNotNull);
          expect(album.songs.first.serverTags!.artists, ['Ed Sheeran']);
          expect(
            album.songs.first.serverTags!.albumId,
            firstRawSong['albumId'],
          );
          expect(
            album.songs.first.serverTags!.artistId,
            firstRawSong['artistId'],
          );
          expect(album.songs.first.serverTags!.coverRef, isNull);
          final frozen = album.songs.first.frozen();
          expect(frozen.serverTags!.albumId, firstRawSong['albumId']);
          expect(frozen.serverTags!.artistId, firstRawSong['artistId']);

          final artist = _ok(await browse.artist('ar-1', cancel: cancel));
          expect(artist.artist.name, 'Adele');
          expect(artist.albums.length, 3);
          expect(artist.albums.first.title, 'Divide 2');

          final playlist = _ok(await browse.playlist('pl-1', cancel: cancel));
          expect(playlist.playlist.name, 'Roadtrip');
          expect(playlist.songs.length, server == 'navidrome' ? 1 : 0);
        },
      );

      test(
        'search3 parses results and uses songCount 5 on first page',
        () async {
          await s.start(
            (r) => respond(
              r,
              data: _fixtureResponse('$server-search3-query-2.json'),
            ),
          );
          final browse = SubsonicLibraryBrowse(
            SubsonicProvider(s.client),
            accountUid: server,
          );

          final result = _ok(await browse.search('Queen', cancel: cancel));
          expect(s.params.single['query'], 'Queen');
          expect(s.params.single['songCount'], '5');
          expect(s.params.single['songOffset'], '0');
          expect(result.artists.items.length, 3);
          expect(result.artists.items.first.name, 'Queen');
          if (server == 'navidrome') {
            expect(result.albums.items.length, 3);
            expect(result.songs.items.length, 3);
            expect(result.songs.nextPageToken, isNull);
          } else {
            expect(result.albums.items, isEmpty);
            expect(result.songs.items, isEmpty);
          }
        },
      );
    });
  }

  test(
    'empty search3 and blank query return empty lists without error',
    () async {
      await s.start((r) => respond(r, data: {'searchResult3': {}}));
      final browse = SubsonicLibraryBrowse(SubsonicProvider(s.client));

      final blank = _ok(await browse.search('   ', cancel: cancel));
      expect(blank.songs.items, isEmpty);
      expect(blank.albums.items, isEmpty);
      expect(blank.artists.items, isEmpty);
      expect(s.requests, isEmpty);

      final empty = _ok(await browse.search('zzzz-none', cancel: cancel));
      expect(empty.songs.items, isEmpty);
      expect(empty.albums.items, isEmpty);
      expect(empty.artists.items, isEmpty);
      expect(s.requests.length, 1);
    },
  );

  test(
    'API errors 40, 70 and HTTP 401 map to authFailed and notFound',
    () async {
      var step = 0;
      await s.start((r) {
        step++;
        if (step == 1) {
          respond(r, code: 40);
        } else if (step == 2) {
          respond(r, code: 70);
        } else {
          r.response.statusCode = 401;
        }
      });
      final browse = SubsonicLibraryBrowse(SubsonicProvider(s.client));

      final e40 = _err(await browse.albums(cancel: cancel));
      expect((e40.kind, e40.statusCode), (SourceErrorKind.authFailed, 40));

      final e70 = _err(await browse.album('missing', cancel: cancel));
      expect((e70.kind, e70.statusCode), (SourceErrorKind.notFound, 70));

      final e401 = _err(await browse.artists(cancel: cancel));
      expect((e401.kind, e401.statusCode), (SourceErrorKind.authFailed, 401));
    },
  );

  test('cover skips empty id, enforces MIME and leading-byte checks separately, and sends size param', () async {
    var step = 0;
    await s.start((r) {
      step++;
      if (step == 1) {
        // Valid JPEG bytes served with non-image Content-Type -> rejected by MIME check.
        r.response.headers.set('content-type', 'text/plain');
        r.response.add([255, 216, 255, 224]);
      } else if (step == 2) {
        // XML payload mislabeled as image/jpeg -> rejected by leading-byte check.
        r.response.headers.set('content-type', 'image/jpeg');
        r.response.write(
          '<subsonic-response status="failed"><error code="70"/></subsonic-response>',
        );
      } else {
        r.response.headers.set('content-type', 'image/jpeg');
        r.response.add([255, 216, 255, 224]);
      }
    });
    final browse = SubsonicLibraryBrowse(SubsonicProvider(s.client));

    expect(_ok(await browse.cover('', size: 300, cancel: cancel)), isNull);
    expect(s.requests, isEmpty);

    expect(
      _ok(await browse.cover('al-mime', size: 300, cancel: cancel)),
      isNull,
    );
    expect(s.params.last['id'], 'al-mime');
    expect(s.params.last['size'], '300');

    expect(
      _ok(await browse.cover('al-xml', size: 300, cancel: cancel)),
      isNull,
    );
    expect(s.params.last['id'], 'al-xml');
    expect(s.params.last['size'], '300');

    final bytes = _ok(await browse.cover('al-2', size: 600, cancel: cancel));
    expect(bytes, [255, 216, 255, 224]);
    expect(s.params.last['id'], 'al-2');
    expect(s.params.last['size'], '600');
  });

  test('failed browse, search and cover HTTP requests never log credentials or query-bearing URLs', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final received = <Uri>[];
    var call = 0;
    server.listen((r) async {
      received.add(r.uri);
      call++;
      r.response.statusCode = call.isOdd ? 500 : 401;
      await r.response.close();
    });
    final http = SourceHttpClient();
    addTearDown(() async {
      http.close();
      await server.close(force: true);
    });

    const userMarker = 'sub-user-secret-99';
    const passMarker = 'sub-pass-secret-88';
    const queryMarker = 'secret-search-marker-77';
    const coverMarker = 'secret-cover-marker-66';

    final address =
        (SourceAddress.parse(
              'http://127.0.0.1:${server.port}/music',
            ) as Ok).value
            as SourceAddress;
    final client = SubsonicClient.login(http, address, userMarker, passMarker);
    final browse = SubsonicLibraryBrowse(
      SubsonicProvider(client),
      accountUid: 'sub-log-1',
    );

    final previousLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final records = <LogRecord>[];
    final logSub = Logger.root.onRecord.listen(records.add);
    addTearDown(() async {
      await logSub.cancel();
      Logger.root.level = previousLevel;
    });

    final albums500 = _err(await browse.albums(cancel: cancel));
    expect(
      (albums500.kind, albums500.statusCode),
      (SourceErrorKind.protocol, 500),
    );

    final albums401 = _err(await browse.albums(cancel: cancel));
    expect(
      (albums401.kind, albums401.statusCode),
      (SourceErrorKind.authFailed, 401),
    );

    final search500 = _err(await browse.search(queryMarker, cancel: cancel));
    expect(
      (search500.kind, search500.statusCode),
      (SourceErrorKind.protocol, 500),
    );

    final search401 = _err(await browse.search(queryMarker, cancel: cancel));
    expect(
      (search401.kind, search401.statusCode),
      (SourceErrorKind.authFailed, 401),
    );

    final cover500 = _err(
      await browse.cover(coverMarker, size: 300, cancel: cancel),
    );
    expect(
      (cover500.kind, cover500.statusCode),
      (SourceErrorKind.protocol, 500),
    );

    final cover401 = _err(
      await browse.cover(coverMarker, size: 300, cancel: cancel),
    );
    expect(
      (cover401.kind, cover401.statusCode),
      (SourceErrorKind.authFailed, 401),
    );

    // Verify requests really went out over HTTP with query parameters.
    expect(received, hasLength(6));
    expect(received[0].path, endsWith('getAlbumList2.view'));
    expect(received[0].queryParameters['u'], userMarker);
    expect(received[0].queryParameters['t'], isNotEmpty);
    expect(received[0].queryParameters['s'], isNotEmpty);
    expect(received[2].path, endsWith('search3.view'));
    expect(received[2].queryParameters['query'], queryMarker);
    expect(received[4].path, endsWith('getCoverArt.view'));
    expect(received[4].queryParameters['id'], coverMarker);

    final tokenValue = received[0].queryParameters['t']!;
    final saltValue = received[0].queryParameters['s']!;
    final forbidden = [
      userMarker,
      passMarker,
      queryMarker,
      coverMarker,
      tokenValue,
      saltValue,
      't=',
      's=',
      'u=',
      'p=',
      'getAlbumList2.view?',
      'search3.view?',
      'getCoverArt.view?',
      '127.0.0.1:${server.port}',
    ];

    expect(records, isNotEmpty);
    for (final record in records) {
      final combined =
          '${record.message} ${record.error ?? ''} ${record.stackTrace ?? ''}';
      for (final marker in forbidden) {
        expect(
          combined,
          isNot(contains(marker)),
          reason: 'Log leaked "$marker": $combined',
        );
      }
    }
  });

  test('every browse and cover request uses interactive priority', () async {
    final http = _RecordingHttp()
      ..handler = (req) {
        if (req.url.path.endsWith('getCoverArt.view')) {
          return SourceResponse(
            status: 200,
            headers: const {'content-type': 'image/png'},
            body: Uint8List.fromList([137, 80, 78, 71]),
          );
        }
        final data = switch (req.url.path.split('/').last) {
          'getAlbum.view' => {
            'album': {'id': 'a', 'name': 'A', 'song': []},
          },
          'getArtist.view' => {
            'artist': {'id': 'r', 'name': 'R', 'album': []},
          },
          'getPlaylist.view' => {
            'playlist': {'id': 'p', 'name': 'P', 'entry': []},
          },
          _ => <String, Object?>{},
        };
        return SourceResponse(
          status: 200,
          headers: const {'content-type': 'application/json'},
          body: Uint8List.fromList(
            utf8.encode(
              jsonEncode({
                'subsonic-response': {'status': 'ok', ...data},
              }),
            ),
          ),
        );
      };
    final address =
        (SourceAddress.parse('http://127.0.0.1:4533') as Ok).value
            as SourceAddress;
    final browse = SubsonicLibraryBrowse(
      SubsonicProvider(SubsonicClient.login(http, address, 'u', 'p')),
    );

    _ok(await browse.newest(cancel: cancel));
    _ok(await browse.albums(cancel: cancel));
    _ok(await browse.artists(cancel: cancel));
    _ok(await browse.playlists(cancel: cancel));
    _ok(await browse.album('a', cancel: cancel));
    _ok(await browse.artist('r', cancel: cancel));
    _ok(await browse.playlist('p', cancel: cancel));
    _ok(await browse.search('q', cancel: cancel));
    _ok(await browse.cover('c', size: 300, cancel: cancel));

    expect(http.requests.length, 10);
    expect(
      http.requests.every((r) => r.priority == SourcePriority.interactive),
      isTrue,
    );
  });

  test('artist fetches getTopSongs and maps song albumId/artistId', () async {
    await s.start((r) {
      if (r.uri.path.endsWith('getArtist.view')) {
        respond(
          r,
          data: {
            'artist': {
              'id': 'ar-ed',
              'name': 'Ed Sheeran',
              'albumCount': 1,
              'album': [
                {
                  'id': 'al-div',
                  'name': 'Divide',
                  'artist': 'Ed Sheeran',
                  'artistId': 'ar-ed',
                },
              ],
            },
          },
        );
      } else if (r.uri.path.endsWith('getTopSongs.view')) {
        respond(
          r,
          data: {
            'topSongs': {
              'song': [
                {
                  'id': 'tr-shape',
                  'title': 'Shape of You',
                  'artist': 'Ed Sheeran',
                  'album': 'Divide',
                  'albumId': 'al-div',
                  'artists': [
                    {'id': 'ar-ed', 'name': 'Ed Sheeran'},
                  ],
                  'duration': 233,
                },
              ],
            },
          },
        );
      }
    });
    final browse = SubsonicLibraryBrowse(
      SubsonicProvider(s.client),
      accountUid: 'acc-1',
    );

    final detail = _ok(await browse.artist('ar-ed', cancel: cancel));
    expect(detail.artist.name, 'Ed Sheeran');
    expect(detail.albums.single.artistId, 'ar-ed');
    expect(detail.topSongs.length, 1);
    expect(detail.topSongs.single.serverTags?.title, 'Shape of You');
    expect(detail.topSongs.single.serverTags?.albumId, 'al-div');
    expect(detail.topSongs.single.serverTags?.artistId, 'ar-ed');
    expect(s.params.last['artist'], 'Ed Sheeran');
    expect(s.params.last['count'], '50');
  });

  test(
    'artist returns empty topSongs when getTopSongs is unsupported',
    () async {
      await s.start((r) {
        if (r.uri.path.endsWith('getArtist.view')) {
          respond(
            r,
            data: {
              'artist': {
                'id': 'ar-ed',
                'name': 'Ed Sheeran',
                'album': [
                  {'id': 'al-div', 'name': 'Divide', 'artist': 'Ed Sheeran'},
                ],
              },
            },
          );
        } else {
          r.response
            ..statusCode = HttpStatus.notFound
            ..write('Not Found');
          r.response.close();
        }
      });
      final browse = SubsonicLibraryBrowse(
        SubsonicProvider(s.client),
        accountUid: 'acc-1',
      );

      final detail = _ok(await browse.artist('ar-ed', cancel: cancel));
      expect(detail.albums.length, 1);
      expect(detail.topSongs, isEmpty);
    },
  );

  test('restored browse returns rateLimited promptly when server replies 503 with long Retry-After', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final limiter = HostLimiter();
    final http = SourceHttpClient(limiter: limiter);
    addTearDown(() async {
      http.close();
      await limiter.dispose();
      await server.close(force: true);
    });
    server.listen((r) async {
      r.response
        ..statusCode = HttpStatus.serviceUnavailable
        ..headers.set('retry-after', '20');
      await r.response.close();
    });

    final address =
        (SourceAddress.parse('http://127.0.0.1:${server.port}') as Ok).value
            as SourceAddress;
    final restored = SubsonicClient.restore(http, address, 'u', {
      'auth': {
        'mode': 'token',
        's': '0123456789abcdef0123456789abcdef',
        't': 'abcdef0123456789abcdef0123456789',
      },
    });
    final browse = SubsonicLibraryBrowse(
      SubsonicProvider(restored),
      accountUid: 'sub-busy',
    );

    final watch = Stopwatch()..start();
    final error = _err(await browse.newest(cancel: cancel));
    expect(error.kind, SourceErrorKind.rateLimited);
    expect(error.statusCode, 503);
    expect(watch.elapsedMilliseconds, lessThan(3000));
  });

  test('restored browse returns rateLimited when pause remaining sits between browse and probe deadlines', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final limiter = HostLimiter();
    final http = SourceHttpClient(limiter: limiter);
    addTearDown(() async {
      http.close();
      await limiter.dispose();
      await server.close(force: true);
    });
    var hits = 0;
    server.listen((r) async {
      hits++;
      r.response
        ..statusCode = HttpStatus.serviceUnavailable
        ..headers.set('retry-after', '10');
      await r.response.close();
    });

    final address =
        (SourceAddress.parse('http://127.0.0.1:${server.port}') as Ok).value
            as SourceAddress;
    // Seed a ~9.5 s host pause: longer than browse's 9 s budget, shorter than
    // the shared probe's 10 s deadline.
    final permit = await limiter.acquire(
      sourceHostKey(address.uri),
      SourcePriority.scan,
    );
    permit
      ..reportRateLimited(const Duration(milliseconds: 9500), statusCode: 503)
      ..release();

    final restored = SubsonicClient.restore(http, address, 'u', {
      'auth': {
        'mode': 'token',
        's': '0123456789abcdef0123456789abcdef',
        't': 'abcdef0123456789abcdef0123456789',
      },
    });
    final browse = SubsonicLibraryBrowse(
      SubsonicProvider(restored),
      accountUid: 'sub-mid-pause',
    );

    final watch = Stopwatch()..start();
    final error = _err(await browse.newest(cancel: cancel));
    expect(error.kind, SourceErrorKind.rateLimited);
    expect(error.statusCode, 503);
    expect(watch.elapsedMilliseconds, lessThan(2000));
    expect(hits, 0);
  });

  test('restored browse returns rateLimited when pause starts during negotiation without cancelling other probe waiters', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final limiter = HostLimiter(interactiveSlots: 1);
    final http = SourceHttpClient(limiter: limiter);
    final slotGate = Completer<void>();
    addTearDown(() async {
      if (!slotGate.isCompleted) slotGate.complete();
      http.close();
      await limiter.dispose();
      await server.close(force: true);
    });
    final holderReached = Completer<void>();
    server.listen((r) async {
      if (r.uri.path == '/hold') {
        if (!holderReached.isCompleted) holderReached.complete();
        await slotGate.future;
        r.response
          ..statusCode = HttpStatus.serviceUnavailable
          ..headers.set('retry-after', '20');
        await r.response.close();
        return;
      }
      r.response.statusCode = HttpStatus.serviceUnavailable;
      await r.response.close();
    });

    final address =
        (SourceAddress.parse('http://127.0.0.1:${server.port}') as Ok).value
            as SourceAddress;
    // Occupy the single interactive slot before starting negotiation.
    final holderFuture = http.send(
      SourceRequest(
        url: address.uri.replace(path: '/hold'),
        priority: SourcePriority.interactive,
      ),
    );
    await holderReached.future;

    final restored = SubsonicClient.restore(http, address, 'u', {
      'auth': {
        'mode': 'token',
        's': '0123456789abcdef0123456789abcdef',
        't': 'abcdef0123456789abcdef0123456789',
      },
    });
    final browse = SubsonicLibraryBrowse(
      SubsonicProvider(restored),
      accountUid: 'sub-during-wait',
    );

    // Another caller shares the probe with no deadline and its own CancelToken.
    final otherCancel = CancelToken();
    final otherWaiter = restored.ensureExtensions(otherCancel);
    var otherDone = false;
    otherWaiter.then<void>((_) => otherDone = true, onError: (_) {});

    final watch = Stopwatch()..start();
    final browseFuture = browse.newest(cancel: cancel);
    await Future<void>.delayed(const Duration(milliseconds: 30));

    // The in-flight holder returns 503 Retry-After 20 while browse waits on probe.
    slotGate.complete();
    await holderFuture;

    final error = _err(await browseFuture);
    expect(error.kind, SourceErrorKind.rateLimited);
    expect(error.statusCode, 503);
    expect(watch.elapsedMilliseconds, lessThan(2000));
    // The other caller's probe waiter is still alive and independently cancellable.
    expect(otherDone, isFalse);
    otherCancel.cancel();
    await expectLater(
      otherWaiter,
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      ),
    );
  });
}
