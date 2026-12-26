import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody_source_api/hilody_source_api.dart';
import 'package:hilody_source_api/net.dart';
import 'package:hilody_subsonic/src/subsonic_client.dart';
import 'package:hilody_subsonic/src/subsonic_provider.dart';
import 'package:hilody_subsonic/src/subsonic_source.dart';
import 'package:hilody_subsonic/src/testing/server.dart';
import 'package:logging/logging.dart';

T value<T>(Result<T, SourceError> result) =>
    result.fold((v) => v, (e) => throw e);

class _ManualTimer implements Timer {
  _ManualTimer(this.delay, this._callback);
  final Duration delay;
  final void Function() _callback;
  bool _active = true;

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;

  @override
  void cancel() {
    _active = false;
  }

  void fire() {
    if (!_active) return;
    _active = false;
    _callback();
  }
}

class _StubSendClient extends Fake implements SourceHttpClient {
  _StubSendClient(this._onSend);
  final Future<Result<SourceResponse, SourceNetError>> Function(
    SourceRequest request,
    CancelToken? cancel,
    Duration? deadline,
    bool deadlineIncludesQueue,
  )
  _onSend;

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
  }) => _onSend(request, cancel, deadline, deadlineIncludesQueue);
}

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
    s = Server(addTearDown);
    cancel = CancelToken();
  });
  test('without credentials connect fails and sends no request', () async {
    await s.start((r) => fail('Unexpected network request'));
    final provider = const SubsonicSource().open(
      CloudOpenRequest(http: s.http, root: s.address.toString(), user: 'u'),
    );
    final result = await provider.connect(cancel: cancel);
    expect(result.fold((_) => null, (e) => e.kind), SourceErrorKind.authFailed);
    expect(s.requests, isEmpty);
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
      final provider = const SubsonicSource().open(
        CloudOpenRequest(
          http: s.http,
          root: s.address.toString(),
          user: 'u',
          storedAuth: auth,
        ),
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
      final provider = const SubsonicSource().open(
        CloudOpenRequest(
          http: s.http,
          root: s.address.toString(),
          user: 'u',
          storedAuth: auth,
        ),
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
    final p = const SubsonicSource().open(
      CloudOpenRequest(
        http: s.http,
        root: s.address.toString(),
        user: 'u',
        password: 'password',
      ),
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
  test('code 70 says the song is gone', () async {
    await s.start((r) {
      r.response.headers.set('content-type', 'application/json');
      respond(r, code: 70);
    });
    final provider = SubsonicProvider(s.client);
    for (final result in [
      await provider.fetchSong('i', cancel: cancel),
      await provider.openRange('i', start: 0, cancel: cancel),
    ]) {
      expect(result.fold((_) => null, (e) => e.trackGone), isTrue);
    }
  });
  test('an HTTP 404 does not say the song is gone', () async {
    await s.start((r) => r.response.statusCode = 404);
    final result = await SubsonicProvider(s.client)
        .openRange('i', start: 0, cancel: cancel);
    expect(result.fold((_) => null, (e) => (e.kind, e.trackGone)), (
      SourceErrorKind.notFound,
      false,
    ));
  });
  test(
    'a server that answers 70 to the extensions call still signs in',
    () async {
      await s.start(
        (r) => respond(
          r,
          code: r.uri.path.contains('getOpenSubsonicExtensions') ? 70 : null,
        ),
      );
      final result = await SubsonicProvider(s.client).connect(cancel: cancel);
      expect(result, isA<Ok<Object?, SourceError>>());
    },
  );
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
  test('fetchSong follows a server that sends only id and title', () async {
    var title = 'Old';
    await s.start(
      (r) => respond(
        r,
        data: {
          'song': {'id': 'i', 'title': title},
        },
      ),
    );
    final provider = SubsonicProvider(s.client);
    final old = value(await provider.fetchSong('i', cancel: cancel));
    title = 'New';
    final next = value(await provider.fetchSong('i', cancel: cancel));
    expect(old.locator, 'i');
    expect(old.revision, isNotNull);
    expect(next.revision, isNot(old.revision));
  });
  test('fetchSong carries the server tags', () async {
    await s.start(
      (r) => respond(
        r,
        data: {
          'song': {
            'id': 'i',
            'title': 'T',
            'artist': 'A',
            'album': 'B',
            'coverArt': 'c',
            'replayGain': {'trackGain': -3, 'trackPeak': 0.5},
          },
        },
      ),
    );
    final tags = value(
      await SubsonicProvider(s.client).fetchSong('i', cancel: cancel),
    ).serverTags!;
    expect(tags.artists, ['A']);
    expect(tags.album, 'B');
    expect(tags.coverRef, 'c');
    expect((tags.rgTrackGain, tags.rgTrackPeak), (-3, 0.5));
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

    final restored = const SubsonicSource().open(
      CloudOpenRequest(
        http: s.http,
        root: s.address.toString(),
        user: 'u',
        storedAuth: {
          'mode': 'token',
          's': '0123456789abcdef0123456789abcdef',
          't': 'abcdef0123456789abcdef0123456789',
        },
      ),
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

    final restored = const SubsonicSource().open(
      CloudOpenRequest(
        http: s.http,
        root: s.address.toString(),
        user: 'u',
        storedAuth: {
          'mode': 'token',
          's': '0123456789abcdef0123456789abcdef',
          't': 'abcdef0123456789abcdef0123456789',
        },
      ),
    ) as SubsonicProvider;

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
      final restored = const SubsonicSource().open(
        CloudOpenRequest(
          http: http,
          root: address.toString(),
          user: 'u',
          storedAuth: {
            'mode': 'token',
            's': '0123456789abcdef0123456789abcdef',
            't': 'abcdef0123456789abcdef0123456789',
          },
        ),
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

  test('failed extension probe falls back to safe defaults without failing API calls and retries later', () async {
    var allowExtensions = false;
    await s.start((r) {
      if (r.uri.path.endsWith('getOpenSubsonicExtensions.view')) {
        if (!allowExtensions) {
          r.response.statusCode = 503;
          return;
        }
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
        final id = r.uri.queryParameters['id'] ?? 's-3';
        respond(
          r,
          data: {
            'song': {'id': id, 'title': 'Song $id'},
          },
        );
        return;
      }
      fail('Unexpected endpoint ${r.uri.path}');
    });

    var clock = DateTime.utc(2026, 12, 17, 12, 0, 0);
    final restored = SubsonicClient.restore(
      s.http,
      s.address,
      'u',
      {
        'auth': {
          'mode': 'token',
          's': '0123456789abcdef0123456789abcdef',
          't': 'abcdef0123456789abcdef0123456789',
        },
      },
      probeRetryCooldown: const Duration(minutes: 1),
      now: () => clock,
    );

    // Probe returns 503 -> getSong still succeeds using safe GET default.
    final first = await restored.getSong('s-1', cancel);
    expect(first['title'], 'Song s-1');
    expect(s.requests.map((r) => r.uri.path.split('/').last).toList(), [
      'getOpenSubsonicExtensions.view',
      'getSong.view',
    ]);
    expect(s.requests.last.method, 'GET');

    // Immediate second call during cooldown skips re-probing and succeeds.
    final second = await restored.getSong('s-2', cancel);
    expect(second['title'], 'Song s-2');
    expect(s.requests.map((r) => r.uri.path.split('/').last).toList(), [
      'getOpenSubsonicExtensions.view',
      'getSong.view',
      'getSong.view',
    ]);

    // After cooldown, probe retries, negotiates formPost and upgrades to POST.
    allowExtensions = true;
    clock = clock.add(const Duration(minutes: 2));
    final third = await restored.getSong('s-3', cancel);
    expect(third['title'], 'Song s-3');
    expect(s.requests.map((r) => r.uri.path.split('/').last).toList(), [
      'getOpenSubsonicExtensions.view',
      'getSong.view',
      'getSong.view',
      'getOpenSubsonicExtensions.view',
      'getSong.view',
    ]);
    expect(s.requests.last.method, 'POST');
    expect(s.requests.last.uri.hasQuery, isFalse);
    expect(restored.formPost, isTrue);
    expect(restored.songLyrics, isTrue);
  });

  test('extension probe wait stays inside caller deadline for solo and shared waiters', () async {
    final firstProbeArrived = Completer<void>();
    final secondProbeArrived = Completer<void>();
    final releaseSecondProbe = Completer<void>();
    var probeCalls = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      if (!releaseSecondProbe.isCompleted) releaseSecondProbe.complete();
      await server.close(force: true);
    });
    server.listen((r) async {
      if (r.uri.path.endsWith('getOpenSubsonicExtensions.view')) {
        probeCalls++;
        if (probeCalls == 1) {
          if (!firstProbeArrived.isCompleted) firstProbeArrived.complete();
          // Hang first probe until teardown.
          await releaseSecondProbe.future;
          await r.response.close();
          return;
        }
        if (!secondProbeArrived.isCompleted) secondProbeArrived.complete();
        await releaseSecondProbe.future;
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
                    {'start': 1000, 'value': 'Shared waiter ok'},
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
    final http = SourceHttpClient(
      limiter: limiter,
      defaultDeadline: const Duration(seconds: 30),
    );
    addTearDown(http.close);
    final address = (SourceAddress.parse(
      'http://127.0.0.1:${server.port}/music',
    ) as Ok<SourceAddress, Object>).value;
    final auth = {
      'auth': {
        'mode': 'token',
        's': '0123456789abcdef0123456789abcdef',
        't': 'abcdef0123456789abcdef0123456789',
      },
    };

    // 1. Solo caller with a short deadline times out promptly instead of waiting 30 s.
    final solo = SubsonicClient.restore(http, address, 'u', auth);
    final sw = Stopwatch()..start();
    await expectLater(
      solo.getSong('s-1', cancel, deadline: const Duration(milliseconds: 120)),
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.timeout,
        ),
      ),
    );
    sw.stop();
    expect(sw.elapsed, lessThan(const Duration(seconds: 2)));

    // 2. Shared waiter with a short deadline times out without aborting the longer waiter.
    final sharedClient = SubsonicClient.restore(http, address, 'u', auth);
    final sharedProvider = SubsonicProvider(sharedClient);
    final lyricsFuture = sharedProvider.fetchLyrics('s-2', cancel: cancel);
    await secondProbeArrived.future.timeout(const Duration(seconds: 2));

    final sw2 = Stopwatch()..start();
    await expectLater(
      sharedClient.getSong(
        's-2',
        cancel,
        deadline: const Duration(milliseconds: 120),
      ),
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.timeout,
        ),
      ),
    );
    sw2.stop();
    expect(sw2.elapsed, lessThan(const Duration(seconds: 2)));

    releaseSecondProbe.complete();
    expect(value(await lyricsFuture), '[00:01.000]Shared waiter ok');
  });

  test('hanging extension probe enters cooldown on deadline, keeps explicit cancel independent, logs fallback without URL, and retries after cooldown', () async {
    final prevLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final logs = <String>[];
    final logSub = Logger('Subsonic').onRecord
        .listen((r) => logs.add('${r.level.name} ${r.message}'));
    addTearDown(() async {
      Logger.root.level = prevLevel;
      await logSub.cancel();
    });

    var hangProbe = true;
    var probeCalls = 0;
    var songCalls = 0;
    final secondProbeArrived = Completer<void>();
    final releaseHungProbes = Completer<void>();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      if (!releaseHungProbes.isCompleted) releaseHungProbes.complete();
      await server.close(force: true);
    });
    server.listen((r) async {
      if (r.uri.path.endsWith('getOpenSubsonicExtensions.view')) {
        probeCalls++;
        if (probeCalls == 2 && !secondProbeArrived.isCompleted) {
          secondProbeArrived.complete();
        }
        if (hangProbe) {
          await releaseHungProbes.future;
          await r.response.close();
          return;
        }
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
      if (r.uri.path.endsWith('getSong.view')) {
        songCalls++;
        final body = r.method == 'POST'
            ? Uri.splitQueryString(await utf8.decoder.bind(r).join())
            : r.uri.queryParameters;
        final id = body['id'] ?? 'unknown';
        respond(
          r,
          data: {
            'song': {'id': id, 'title': 'Song $id'},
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
    final http = SourceHttpClient(
      limiter: limiter,
      defaultDeadline: const Duration(seconds: 30),
    );
    addTearDown(http.close);
    final address = (SourceAddress.parse(
      'http://127.0.0.1:${server.port}/music',
    ) as Ok<SourceAddress, Object>).value;
    var clock = DateTime.utc(2026, 12, 17, 12, 0, 0);
    final restored = SubsonicClient.restore(
      http,
      address,
      'u',
      {
        'auth': {
          'mode': 'token',
          's': '0123456789abcdef0123456789abcdef',
          't': 'abcdef0123456789abcdef0123456789',
        },
      },
      probeRetryCooldown: const Duration(minutes: 1),
      now: () => clock,
    );

    // 1. First call times out on the hanging probe and enters cooldown.
    await expectLater(
      restored.getSong(
        's-1',
        cancel,
        deadline: const Duration(milliseconds: 100),
      ),
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.timeout,
        ),
      ),
    );
    expect(probeCalls, 1);
    expect(songCalls, 0);
    expect(restored.extensionsPending, isTrue);
    expect(
      logs.any(
        (m) => m.contains('extensions probe failed (timeout), using defaults'),
      ),
      isTrue,
    );
    expect(logs.any((m) => m.contains('127.0.0.1:${server.port}')), isFalse);

    // 2. Immediate next call during cooldown skips probe and reaches getSong.
    final duringCooldown = await restored.getSong(
      's-2',
      cancel,
      deadline: const Duration(milliseconds: 500),
    );
    expect(duringCooldown['title'], 'Song s-2');
    expect(probeCalls, 1);
    expect(songCalls, 1);

    // 3. After cooldown, explicit caller cancel does NOT set a new cooldown.
    clock = clock.add(const Duration(minutes: 2));
    final explicitCancel = CancelToken();
    final cancelledFuture = restored.getSong('s-3', explicitCancel);
    await secondProbeArrived.future.timeout(const Duration(seconds: 2));
    explicitCancel.cancel();
    await expectLater(
      cancelledFuture,
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.cancelled,
        ),
      ),
    );
    expect(probeCalls, 2);

    // 4. Next call right after explicit cancel retries negotiation immediately
    // and upgrades to POST once extensions succeed.
    hangProbe = false;
    final afterRecovery = await restored.getSong('s-4', cancel);
    expect(afterRecovery['title'], 'Song s-4');
    expect(probeCalls, 3);
    expect(songCalls, 2);
    expect(restored.formPost, isTrue);
    expect(restored.songLyrics, isTrue);
    expect(restored.extensionsPending, isFalse);
  });

  test('host backoff after probe 503 respects caller deadline, logs fallback, and avoids late song request', () async {
    final prevLevel = Logger.root.level;
    Logger.root.level = Level.ALL;
    final logs = <String>[];
    final logSub = Logger('Subsonic').onRecord
        .listen((r) => logs.add('${r.level.name} ${r.message}'));
    addTearDown(() async {
      Logger.root.level = prevLevel;
      await logSub.cancel();
    });

    var probeCalls = 0;
    var songCalls = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((r) async {
      if (r.uri.path.endsWith('getOpenSubsonicExtensions.view')) {
        probeCalls++;
        r.response.statusCode = 503;
        r.response.headers.set('retry-after', '2');
        await r.response.close();
        return;
      }
      if (r.uri.path.endsWith('getSong.view')) {
        songCalls++;
        respond(
          r,
          data: {
            'song': {'id': 's-1', 'title': 'Late Song'},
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
    final http = SourceHttpClient(
      limiter: limiter,
      defaultDeadline: const Duration(seconds: 30),
    );
    addTearDown(http.close);
    final address = (SourceAddress.parse(
      'http://127.0.0.1:${server.port}/music',
    ) as Ok<SourceAddress, Object>).value;
    final restored = SubsonicClient.restore(http, address, 'u', {
      'auth': {
        'mode': 'token',
        's': '0123456789abcdef0123456789abcdef',
        't': 'abcdef0123456789abcdef0123456789',
      },
    });

    final sw = Stopwatch()..start();
    await expectLater(
      restored.getSong(
        's-1',
        cancel,
        deadline: const Duration(milliseconds: 150),
      ),
      throwsA(
        isA<SourceError>()
            .having((e) => e.kind, 'kind', SourceErrorKind.rateLimited)
            .having((e) => e.statusCode, 'statusCode', 503),
      ),
    );
    sw.stop();
    expect(sw.elapsed, lessThan(const Duration(milliseconds: 800)));
    expect(probeCalls, 1);
    expect(songCalls, 0);
    expect(
      logs.any(
        (m) =>
            m.contains('extensions probe failed (rateLimited), using defaults'),
      ),
      isTrue,
    );
    expect(logs.any((m) => m.contains('127.0.0.1:${server.port}')), isFalse);
  });

  test('probe wait is subtracted from caller deadline before sending API request', () async {
    var clock = DateTime.utc(2026, 12, 17, 12, 0, 0);
    final timers = <_ManualTimer>[];
    Duration? songDeadline;
    bool? songDeadlineIncludesQueue;
    final stubHttp = _StubSendClient((
      request,
      reqCancel,
      deadline,
      deadlineIncludesQueue,
    ) async {
      if (request.url.path.endsWith('getOpenSubsonicExtensions.view')) {
        // Probe consumes 80% (400 ms) of the caller's 500 ms deadline.
        clock = clock.add(const Duration(milliseconds: 400));
        final bytes = Uint8List.fromList(
          utf8.encode(
            jsonEncode({
              'subsonic-response': {
                'status': 'ok',
                'version': '1.16.1',
                'openSubsonicExtensions': const <Object>[],
              },
            }),
          ),
        );
        return Ok(SourceResponse(status: 200, headers: const {}, body: bytes));
      }
      songDeadline = deadline;
      songDeadlineIncludesQueue = deadlineIncludesQueue;
      return const Err(SourceNetError(SourceNetErrorKind.timeout));
    });
    final address = (SourceAddress.parse(
      'http://127.0.0.1:4533/music',
    ) as Ok<SourceAddress, Object>).value;
    final restored = SubsonicClient.restore(
      stubHttp,
      address,
      'u',
      {
        'auth': {
          'mode': 'token',
          's': '0123456789abcdef0123456789abcdef',
          't': 'abcdef0123456789abcdef0123456789',
        },
      },
      now: () => clock,
      timer: (delay, cb) {
        final t = _ManualTimer(delay, cb);
        timers.add(t);
        return t;
      },
    );

    await expectLater(
      restored.getSong(
        's-1',
        cancel,
        deadline: const Duration(milliseconds: 500),
      ),
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.timeout,
        ),
      ),
    );

    // Only the remaining 100 ms (20%) is passed to SourceHttpClient with queue
    // wait included, and no duplicate client timer is left running.
    expect(songDeadline, const Duration(milliseconds: 100));
    expect(songDeadlineIncludesQueue, isTrue);
    expect(timers.where((t) => t.isActive), isEmpty);
  });

  test('three sent Subsonic timeouts trigger host backoff for the fourth call', () async {
    final held = <Completer<void>>[];
    var songCalls = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      for (final gate in held) {
        if (!gate.isCompleted) gate.complete();
      }
      await server.close(force: true);
    });
    server.listen((r) async {
      if (r.uri.path.endsWith('getSong.view')) {
        songCalls++;
        if (songCalls <= 3) {
          final gate = Completer<void>();
          held.add(gate);
          await gate.future;
          await r.response.close();
          return;
        }
        respond(
          r,
          data: {
            'song': {'id': r.uri.queryParameters['id'] ?? 's-4', 'title': 'Ok'},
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
    final http = SourceHttpClient(
      limiter: limiter,
      defaultDeadline: const Duration(seconds: 30),
    );
    addTearDown(http.close);
    final address = (SourceAddress.parse(
      'http://127.0.0.1:${server.port}/music',
    ) as Ok<SourceAddress, Object>).value;
    final client = SubsonicClient.restore(http, address, 'u', {
      'auth': {
        'mode': 'token',
        's': '0123456789abcdef0123456789abcdef',
        't': 'abcdef0123456789abcdef0123456789',
      },
      'open_subsonic': false,
      'form_post': false,
      'song_lyrics': false,
    });

    for (var i = 1; i <= 3; i++) {
      await expectLater(
        client.getSong(
          's-$i',
          cancel,
          deadline: const Duration(milliseconds: 120),
        ),
        throwsA(
          isA<SourceError>().having(
            (e) => e.kind,
            'kind',
            SourceErrorKind.timeout,
          ),
        ),
      );
    }
    expect(songCalls, 3);

    // The fourth call must be held by HostLimiter backoff (2 s > 150 ms) and
    // never reach the server, even though the server would answer immediately.
    await expectLater(
      client.getSong(
        's-4',
        cancel,
        deadline: const Duration(milliseconds: 150),
      ),
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.timeout,
        ),
      ),
    );
    expect(songCalls, 3);
  });

  test('shared probe runs at interactive priority with its own deadline regardless of first caller', () async {
    final probeArrived = Completer<void>();
    final releaseProbe = Completer<void>();
    final hungScans = <Completer<void>>[];
    final fourScansHung = Completer<void>();
    var probeCalls = 0;

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      if (!releaseProbe.isCompleted) releaseProbe.complete();
      for (final g in hungScans) {
        if (!g.isCompleted) g.complete();
      }
      await server.close(force: true);
    });
    server.listen((r) async {
      if (r.uri.path.endsWith('/scan-hang')) {
        final gate = Completer<void>();
        hungScans.add(gate);
        if (hungScans.length == 4 && !fourScansHung.isCompleted) {
          fourScansHung.complete();
        }
        await gate.future;
        r.response.statusCode = 200;
        await r.response.close();
        return;
      }
      if (r.uri.path.endsWith('getOpenSubsonicExtensions.view')) {
        probeCalls++;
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
                    {'start': 500, 'value': 'Interactive ok'},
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

    final limiter = HostLimiter(scanSlots: 4, interactiveSlots: 2);
    addTearDown(limiter.dispose);
    final http = SourceHttpClient(
      limiter: limiter,
      defaultDeadline: const Duration(seconds: 30),
    );
    addTearDown(http.close);
    final address = (SourceAddress.parse(
      'http://127.0.0.1:${server.port}/music',
    ) as Ok<SourceAddress, Object>).value;

    // Occupy all 4 scan slots so a scan-priority probe would block indefinitely.
    final scanCancel = CancelToken();
    addTearDown(scanCancel.cancel);
    final scans = [
      for (var i = 0; i < 4; i++)
        http.send(
          SourceRequest(
            url: address.uri.replace(path: '/music/scan-hang'),
            priority: SourcePriority.scan,
          ),
          cancel: scanCancel,
        ),
    ];
    await fourScansHung.future.timeout(const Duration(seconds: 2));

    final restored = SubsonicClient.restore(http, address, 'u', {
      'auth': {
        'mode': 'token',
        's': '0123456789abcdef0123456789abcdef',
        't': 'abcdef0123456789abcdef0123456789',
      },
    });
    final provider = SubsonicProvider(restored);

    // First caller is scan-priority with a short 80 ms deadline; second caller
    // is interactive with no short deadline.
    final scanFuture = restored.getSong(
      's-1',
      cancel,
      deadline: const Duration(milliseconds: 80),
    );
    final lyricsFuture = provider.fetchLyrics('s-2', cancel: cancel);

    // Probe reaches the server immediately despite saturated scan slots.
    await probeArrived.future.timeout(const Duration(seconds: 1));

    // First caller times out at 80 ms, but the shared probe stays alive.
    await expectLater(
      scanFuture,
      throwsA(
        isA<SourceError>().having(
          (e) => e.kind,
          'kind',
          SourceErrorKind.timeout,
        ),
      ),
    );

    // Releasing the probe after first caller's timeout lets the second caller
    // negotiate extensions and fetch structured lyrics on the same probe.
    releaseProbe.complete();
    expect(value(await lyricsFuture), '[00:00.500]Interactive ok');
    expect(probeCalls, 1);
    expect(restored.formPost, isTrue);
    expect(restored.songLyrics, isTrue);

    scanCancel.cancel();
    for (final g in hungScans) {
      if (!g.isCompleted) g.complete();
    }
    await Future.wait(scans);
  });

  test('probe deadline bounds lyrics wait when probe hangs and sets retry cooldown', () async {
    final heldProbes = <Completer<void>>[];
    var probeCalls = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() async {
      for (final gate in heldProbes) {
        if (!gate.isCompleted) gate.complete();
      }
      await server.close(force: true);
    });
    server.listen((r) async {
      if (r.uri.path.endsWith('getOpenSubsonicExtensions.view')) {
        probeCalls++;
        final gate = Completer<void>();
        heldProbes.add(gate);
        await gate.future;
        await r.response.close();
        return;
      }
      if (r.uri.path.endsWith('getSong.view')) {
        respond(
          r,
          data: {
            'song': {'id': 's-1', 'artist': 'Artist', 'title': 'Song 1'},
          },
        );
        await r.response.close();
        return;
      }
      if (r.uri.path.endsWith('getLyrics.view')) {
        respond(
          r,
          data: {
            'lyrics': {'value': 'Legacy line'},
          },
        );
        await r.response.close();
        return;
      }
      r.response.statusCode = 404;
      await r.response.close();
    });

    final http = SourceHttpClient(defaultDeadline: const Duration(seconds: 30));
    addTearDown(http.close);
    final address = (SourceAddress.parse(
      'http://127.0.0.1:${server.port}/music',
    ) as Ok<SourceAddress, Object>).value;
    final authConfig = {
      'auth': {
        'mode': 'token',
        's': '0123456789abcdef0123456789abcdef',
        't': 'abcdef0123456789abcdef0123456789',
      },
    };
    expect(
      SubsonicClient.restore(http, address, 'u', authConfig).probeDeadline,
      const Duration(seconds: 10),
    );

    var clock = DateTime.utc(2026, 12, 18, 0, 0, 0);
    final restored = SubsonicClient.restore(
      http,
      address,
      'u',
      authConfig,
      probeDeadline: const Duration(milliseconds: 100),
      probeRetryCooldown: const Duration(minutes: 1),
      now: () => clock,
    );
    final provider = SubsonicProvider(restored);

    // fetchLyrics passes no caller deadline; the probe's own deadline must
    // bound the hang well below http.defaultDeadline (30 s), fall back to
    // legacy lyrics, and start the retry cooldown.
    final first = await provider
        .fetchLyrics('s-1', cancel: cancel)
        .timeout(const Duration(seconds: 2));
    expect(value(first), 'Legacy line');
    expect(probeCalls, 1);
    expect(restored.extensionsPending, isTrue);

    // Immediate next lyrics fetch skips the probe during cooldown.
    final second = await provider
        .fetchLyrics('s-1', cancel: cancel)
        .timeout(const Duration(seconds: 2));
    expect(value(second), 'Legacy line');
    expect(probeCalls, 1);
  });
}
