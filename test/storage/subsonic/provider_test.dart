import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/foundation/async/cancel_token.dart';
import 'package:hilody/src/foundation/result.dart';
import 'package:hilody/src/storage/data/net/host_limiter.dart';
import 'package:hilody/src/storage/data/net/source_http_client.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_client.dart';
import 'package:hilody/src/storage/data/subsonic/subsonic_provider.dart';
import 'package:hilody/src/storage/domain/cloud/remote_scan_provider.dart';
import 'package:hilody/src/storage/domain/cloud/source_error.dart';
import 'package:hilody/src/storage/domain/net/source_address.dart';
import 'package:hilody/src/storage/domain/net/source_http_types.dart';
import 'package:hilody/src/storage/domain/net/source_net_error.dart';
import 'package:hilody/src/storage/state/subsonic_provider_factory.dart';
import 'package:hilody/src/storage/state/webdav_provider_factory.dart';

import 'server.dart';

T value<T>(Result<T, SourceError> result) =>
    result.fold((v) => v, (e) => throw e);

class _RangeClient extends Fake implements SourceHttpClient {
  late SourceRequest request;

  @override
  Future<Result<SourceStreamResponse, SourceNetError>> openRange(
    SourceRequest request, {
    CancelToken? cancel,
    Duration? deadline,
  }) async {
    this.request = request;
    return Ok(
      SourceStreamResponse(
        status: 206,
        headers: const {},
        body: const Stream.empty(),
        close: () {},
      ),
    );
  }
}

void main() {
  late Server s;
  late CancelToken cancel;
  setUp(() {
    s = Server();
    cancel = CancelToken();
  });
  test('factories reject missing or conflicting credentials', () async {
    await s.start((r) => fail('Unexpected network request'));
    for (final create in [createSubsonicProvider, createWebDavProvider]) {
      for (final both in [false, true]) {
        expect(
          () => create(
            client: s.http,
            address: s.address,
            username: 'u',
            password: both ? 'password' : null,
            storedAuth: both ? {} : null,
          ),
          throwsArgumentError,
        );
      }
    }
  });
  for (final params in [
    {
      's': '0123456789abcdef0123456789abcdef',
      't': 'abcdef0123456789abcdef0123456789',
    },
    {'p': 'enc:70c3a47373'},
  ]) {
    final mode = params.containsKey('p') ? 'password' : 'token';
    test('stored $mode credentials survive connect unchanged', () async {
      await s.start((r) => respond(r));
      final auth = {'mode': mode, ...params};
      final provider = createSubsonicProvider(
        client: s.http,
        address: s.address,
        username: 'u',
        storedAuth: auth,
      );
      final result = value(await provider.connect(cancel: cancel));
      expect(result.auth, auth);
      final expected = {
        'u': 'u',
        'v': '1.16.1',
        'c': 'Hilody',
        'f': 'json',
        ...params,
      };
      expect(s.params, [expected, expected]);
    });
  }
  test('malformed stored credentials fail on connect before HTTP', () async {
    await s.start((r) => respond(r));
    for (final auth in <Map<String, Object?>>[
      {},
      {'mode': 'unknown', 'p': 'enc:70'},
      {'mode': 'token', 't': 42},
      {'mode': 'token', 's': 'bad', 't': 'bad'},
      {'mode': 'password', 'p': 'enc:xyz'},
      {'mode': 'password', 'p': 'plaintext'},
    ]) {
      final provider = createSubsonicProvider(
        client: s.http,
        address: s.address,
        username: 'u',
        storedAuth: auth,
      );
      final result = await provider.connect(cancel: cancel);
      expect(
        result.fold((_) => null, (e) => e.kind),
        SourceErrorKind.authFailed,
      );
    }
    expect(s.requests, isEmpty);
  });
  test('factory is passive, rejects folders and exposes no scanner', () async {
    await s.start((r) => respond(r, code: 40));
    final p = createSubsonicProvider(
      client: s.http,
      address: s.address,
      username: 'u',
      password: 'password',
    );
    expect(p, isNot(isA<RemoteScanProvider>()));
    expect(await p.browseFolders(null, cancel: cancel), isA<Err>());
    expect(s.requests, isEmpty);
    final result = await p.connect(cancel: cancel);
    expect(result.fold((_) => null, (e) => e.kind), SourceErrorKind.authFailed);
  });
  test(
    'adapter requests identity encoding before transport defaults',
    () async {
      await s.start((r) => fail('Unexpected network request'));
      final http = _RangeClient();
      final client = SubsonicClient.login(http, s.address, 'u', 'password');
      value(
        await SubsonicProvider(client).openRange('i', start: 0, cancel: cancel),
      ).close();
      expect(http.request.headers['Accept-Encoding'], 'identity');
    },
  );
  for (final (code, kind) in [
    (70, SourceErrorKind.notFound),
    (40, SourceErrorKind.authFailed),
    (41, SourceErrorKind.authUnsupported),
  ]) {
    test('stream maps JSON error $code at HTTP 200', () async {
      await s.start((r) {
        r.response.headers.set(
          'content-type',
          'application/json; charset=utf-8',
        );
        respond(r, code: code);
      });
      final result = await SubsonicProvider(s.client)
          .openRange('i', start: 0, cancel: cancel);
      expect(result.fold((_) => null, (e) => (e.kind, e.statusCode)), (
        kind,
        code,
      ));
    });
  }
  test('stream maps XML errors at HTTP 200', () async {
    await s.start((r) {
      r.response.headers.set('content-type', 'text/xml');
      r.response.write(
        '<subsonic-response xmlns="http://subsonic.org/restapi" status="failed"><error code="41"/></subsonic-response>',
      );
    });
    final result = await SubsonicProvider(s.client)
        .openRange('i', start: 0, cancel: cancel);
    expect(
      result.fold((_) => null, (e) => e.kind),
      SourceErrorKind.authUnsupported,
    );
  });
  test('stream rejects oversized JSON errors', () async {
    await s.start((r) {
      r.response.headers.set('content-type', 'application/json');
      r.response.write(' ' * (64 * 1024));
      respond(r, code: 70);
    });
    final result = await SubsonicProvider(s.client)
        .openRange('i', start: 0, cancel: cancel);
    expect(result.fold((_) => null, (e) => e.kind), SourceErrorKind.protocol);
  });
  test('getSong accepts a matching numeric id', () async {
    await s.start(
      (r) => respond(
        r,
        data: {
          'song': {'id': 123},
        },
      ),
    );
    expect((await s.client.getSong('123', cancel))['id'], 123);
  });
  for (final status in [200, 206]) {
    test('raw range preserves status $status and byte encoding', () async {
      await s.start((r) {
        r.response
          ..headers.set('content-type', 'audio/mpeg')
          ..statusCode = status
          ..add([2, 3]);
      });
      final r = value(
        await SubsonicProvider(s.client)
            .openRange('i+d', start: 1, endInclusive: 2, cancel: cancel),
      );
      expect(r.status, status);
      expect(await r.body.expand((b) => b).toList(), [2, 3]);
      expect(s.requests.single.headers.value('range'), 'bytes=1-2');
      expect(s.requests.single.headers.value('accept-encoding'), 'identity');
      expect(s.params.single['id'], 'i+d');
      expect(s.params.single['format'], 'raw');
      expect(s.params.single['estimateContentLength'], 'false');
    });
  }
  test(
    'cover rejects XML, JSON, and non-image bytes even at status 200',
    () async {
      await s.start((r) {
        r.response.headers.set(
          'content-type',
          s.requests.length == 3 ? 'text/plain' : 'image/jpeg',
        );
        r.response.add(
          [
            [60],
            [123],
            [255],
            [255, 216],
          ][s.requests.length - 1],
        );
      });
      final p = SubsonicProvider(s.client);
      expect(value(await p.fetchCover('', cancel: cancel)), isNull);
      expect(s.requests, isEmpty);
      for (var i = 0; i < 3; i++) {
        expect(value(await p.fetchCover('cover', cancel: cancel)), isNull);
      }
      expect(value(await p.fetchCover('cover', cancel: cancel)), [255, 216]);
      expect(s.params.last['id'], 'cover');
    },
  );
  test('lyrics prefer synced main and retain offset', () async {
    await s.start(
      (r) => respond(
        r,
        data: {
          'lyricsList': {
            'structuredLyrics': [
              {
                'synced': true,
                'line': [
                  {'start': 0, 'value': 'alt'},
                ],
              },
              {
                'kind': 'main',
                'synced': true,
                'offset': -20,
                'line': [
                  {'start': 62123, 'value': 'main'},
                ],
              },
              {
                'kind': 'main',
                'synced': false,
                'line': [
                  {'value': 'plain'},
                ],
              },
            ],
          },
        },
      ),
    );
    s.client.songLyrics = true;
    expect(
      value(await SubsonicProvider(s.client).fetchLyrics('i', cancel: cancel)),
      '[offset:-20]\n[01:02.123]main',
    );
    expect(s.requests.single.uri.path, endsWith('getLyricsBySongId.view'));
  });
  test('legacy lyrics resolve artist and title from song id', () async {
    await s.start(
      (r) => respond(
        r,
        data: s.requests.length == 1
            ? {
                'song': {'id': 'i', 'artist': 'A+B', 'title': 'T'},
              }
            : {
                'lyrics': {'value': 'plain'},
              },
      ),
    );
    expect(
      value(await SubsonicProvider(s.client).fetchLyrics('i', cancel: cancel)),
      'plain',
    );
    expect(s.params.last['artist'], 'A+B');
    expect(s.params.last['title'], 'T');
    expect(s.requests.last.uri.path, endsWith('getLyrics.view'));
  });

  test(
    'stalled 200 structured stream error times out and releases host permit',
    () async {
      final stall = Completer<void>();
      addTearDown(() {
        if (!stall.isCompleted) stall.complete();
      });
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      var calls = 0;
      server.listen((r) async {
        calls++;
        if (calls == 1) {
          r.response
            ..statusCode = 200
            ..headers.set('content-type', 'application/json')
            ..write('{"subsonic-response":');
          await r.response.flush();
          await stall.future;
          await r.response.close();
          return;
        }
        r.response
          ..statusCode = 206
          ..headers.set('content-type', 'audio/mpeg')
          ..add([1, 2, 3]);
        await r.response.close();
      });

      final limiter = HostLimiter(playbackSlots: 1);
      addTearDown(limiter.dispose);
      final http = SourceHttpClient(limiter: limiter);
      addTearDown(http.close);
      final parsed = SourceAddress.parse('http://127.0.0.1:${server.port}');
      final address = (parsed as Ok<SourceAddress, Object>).value;
      final client = SubsonicClient.login(
        http,
        address,
        'u',
        'p',
        errorBodyTimeout: const Duration(milliseconds: 120),
      );
      final provider = SubsonicProvider(client);

      final first = await provider.openRange('i', start: 0, cancel: cancel);
      expect(first.fold((_) => null, (e) => e.kind), SourceErrorKind.timeout);

      // Single playback permit must be released so the next stream succeeds.
      final second = value(
        await provider.openRange('i', start: 0, cancel: cancel),
      );
      expect(await second.body.expand((b) => b).toList(), [1, 2, 3]);
    },
  );

  test('restored provider lazily negotiates extensions and fetches structured lyrics', () async {
    await s.start((r) {
      if (r.uri.path.endsWith('getOpenSubsonicExtensions.view')) {
        respond(
          r,
          data: {
            'openSubsonicExtensions': [
              {
                'name': 'songLyrics',
                'versions': [1],
              },
              {
                'name': 'formPost',
                'versions': [1],
              },
            ],
          },
        );
        return;
      }
      if (r.uri.path.endsWith('getLyricsBySongId.view')) {
        respond(
          r,
          data: {
            'lyricsList': {
              'structuredLyrics': [
                {
                  'kind': 'main',
                  'synced': true,
                  'line': [
                    {'start': 1000, 'value': 'Restored line'},
                  ],
                },
              ],
            },
          },
        );
        return;
      }
      fail('Unexpected endpoint ${r.uri.path}');
    });

    final restored = createSubsonicProvider(
      client: s.http,
      address: s.address,
      username: 'u',
      storedAuth: {
        'mode': 'token',
        's': '0123456789abcdef0123456789abcdef',
        't': 'abcdef0123456789abcdef0123456789',
      },
    );
    final first = value(await restored.fetchLyrics('song-1', cancel: cancel));
    expect(first, '[00:01.000]Restored line');
    expect(s.requests.map((r) => r.uri.path.split('/').last).toList(), [
      'getOpenSubsonicExtensions.view',
      'getLyricsBySongId.view',
    ]);

    // Second fetch reuses negotiated flags without re-probing extensions.
    final second = value(await restored.fetchLyrics('song-2', cancel: cancel));
    expect(second, '[00:01.000]Restored line');
    expect(s.requests.map((r) => r.uri.path.split('/').last).toList(), [
      'getOpenSubsonicExtensions.view',
      'getLyricsBySongId.view',
      'getLyricsBySongId.view',
    ]);
  });

  test('restored client negotiates formPost on first non-lyrics API call (getSong) with no query credentials', () async {
    await s.start((r) {
      if (r.uri.path.endsWith('getOpenSubsonicExtensions.view')) {
        respond(
          r,
          data: {
            'openSubsonicExtensions': [
              {
                'name': 'formPost',
                'versions': [1],
              },
              {
                'name': 'songLyrics',
                'versions': [1],
              },
            ],
          },
        );
        return;
      }
      if (r.uri.path.endsWith('getSong.view')) {
        respond(
          r,
          data: {
            'song': {'id': 's-42', 'title': 'POST Song'},
          },
        );
        return;
      }
      fail('Unexpected endpoint ${r.uri.path}');
    });

    final restored = createSubsonicProvider(
      client: s.http,
      address: s.address,
      username: 'u',
      storedAuth: {
        'mode': 'token',
        's': '0123456789abcdef0123456789abcdef',
        't': 'abcdef0123456789abcdef0123456789',
      },
    );

    final song = await restored.client.getSong('s-42', cancel);
    expect(song['title'], 'POST Song');
    expect(s.requests.map((r) => r.uri.path.split('/').last).toList(), [
      'getOpenSubsonicExtensions.view',
      'getSong.view',
    ]);
    final getSongReq = s.requests.last;
    expect(getSongReq.method, 'POST');
    expect(getSongReq.uri.hasQuery, isFalse);
    expect(s.params.last['id'], 's-42');
    expect(s.params.last['t'], 'abcdef0123456789abcdef0123456789');
  });

  test(
    'cancelling first waiter of ensureExtensions does not abort second waiter',
    () async {
      final probeArrived = Completer<void>();
      final releaseProbe = Completer<void>();
      final seenRequests = <({String method, Uri uri})>[];
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() async {
        if (!releaseProbe.isCompleted) releaseProbe.complete();
        await server.close(force: true);
      });
      server.listen((r) async {
        seenRequests.add((method: r.method, uri: r.uri));
        if (r.uri.path.endsWith('getOpenSubsonicExtensions.view')) {
          if (!probeArrived.isCompleted) probeArrived.complete();
          await releaseProbe.future;
          respond(
            r,
            data: {
              'openSubsonicExtensions': [
                {
                  'name': 'formPost',
                  'versions': [1],
                },
                {
                  'name': 'songLyrics',
                  'versions': [1],
                },
              ],
            },
          );
          await r.response.close();
          return;
        }
        if (r.uri.path.endsWith('getLyricsBySongId.view')) {
          respond(
            r,
            data: {
              'lyricsList': {
                'structuredLyrics': [
                  {
                    'kind': 'main',
                    'synced': true,
                    'line': [
                      {'start': 500, 'value': 'Second survives'},
                    ],
                  },
                ],
              },
            },
          );
          await r.response.close();
          return;
        }
        r.response.statusCode = 404;
        await r.response.close();
      });

      final limiter = HostLimiter();
      addTearDown(limiter.dispose);
      final http = SourceHttpClient(limiter: limiter);
      addTearDown(http.close);
      final address = (SourceAddress.parse(
        'http://127.0.0.1:${server.port}/music',
      ) as Ok<SourceAddress, Object>).value;
      final restored = createSubsonicProvider(
        client: http,
        address: address,
        username: 'u',
        storedAuth: {
          'mode': 'token',
          's': '0123456789abcdef0123456789abcdef',
          't': 'abcdef0123456789abcdef0123456789',
        },
      );
      final cancel1 = CancelToken();
      final cancel2 = CancelToken();

      final firstFuture = restored.fetchLyrics('song-1', cancel: cancel1);
      await probeArrived.future.timeout(const Duration(seconds: 2));
      final secondFuture = restored.fetchLyrics('song-2', cancel: cancel2);

      // First waiter cancels; probe stays alive for second waiter.
      cancel1.cancel();
      final firstResult = await firstFuture;
      expect(
        firstResult.fold((_) => null, (e) => e.kind),
        SourceErrorKind.cancelled,
      );

      releaseProbe.complete();
      final secondLyrics = value(await secondFuture);
      expect(secondLyrics, '[00:00.500]Second survives');
      expect(seenRequests.last.method, 'POST');
      expect(seenRequests.last.uri.hasQuery, isFalse);
      expect(
        seenRequests
            .where((r) => r.uri.path.endsWith('getOpenSubsonicExtensions.view'))
            .length,
        1,
      );
    },
  );
}
