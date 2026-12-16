import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/hls/flat_refusal.dart';
import 'package:kanaru/src/online/data/proxy/hls/hls_aes.dart';
import 'package:kanaru/src/online/data/proxy/hls/hls_open.dart';
import 'package:kanaru/src/online/data/proxy/hls/hls_segment_fetch.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:kanaru/src/playback/data/stream_proxy/proxy_refusal.dart';
import 'package:kanaru/src/online/data/proxy/upstream_judge.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/playback/data/remote_open_coordinator.dart';
import 'package:kanaru/src/foundation/async/cancel_token.dart';

import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import 'support/fmp4_builder.dart';
import 'support/hls_fixtures.dart';
import 'support/hls_rig.dart' show segmentBytes;
import 'support/hls_upstream.dart';

Uint8List _throwingDecryptor(Uint8List key, Uint8List iv, Uint8List data) {
  throw StateError('decrypt boom');
}

var _decryptMarkerOnMainIsolate = false;

Uint8List _markingDecryptor(Uint8List key, Uint8List iv, Uint8List data) {
  _decryptMarkerOnMainIsolate = true;
  return decryptAes128Cbc(key, iv, data);
}

void main() {
  late HlsUpstream up;
  final logs = RigLogs();
  setUp(() async {
    up = await HlsUpstream.start();
    logs.start();
    up.text('/media.m3u8', mediaText(segments: 4));
    up.put('/init.mp4', buildInit());
    for (var k = 0; k < 4; k++) {
      up.put('/seg/$k.m4s', segmentBytes(k));
    }
  });
  tearDown(() async {
    await logs.stopAndCheckToken('no-token');
    await up.close();
  });

  Future<HlsOpenResult> openFlat(
    ProxyLimits limits,
    String path,
    String cookie,
  ) => openHls(
    hlsAnswer(path, {'cookie': cookie}),
    testView,
    client: up.client,
    limits: limits,
    clock: () => DateTime.utc(2026, 12, 2),
    cancel: CancelToken(),
    left: () => const Duration(seconds: 5),
  );

  /// What the fetcher reads at the start of a fetch; a test moves them.
  late HlsFlat flat;
  late int gen;
  UpstreamSite? site;

  Future<SegmentFetcher> fetcher([
    ProxyLimits limits = const ProxyLimits(),
  ]) async {
    flat = okValue(await openFlat(limits, '/media.m3u8', 'sid=1'));
    gen = 1;
    site = testView.site;
    return SegmentFetcher(
      current: () => (flat: flat, gen: gen, site: site),
      refusal: (why) => failureOfRefusal(
        why,
        installId: testView.installId,
        sourceName: testView.name,
      ),
      client: up.client,
      limits: limits,
      clock: const SystemOpenClock(),
    );
  }

  String? codeOf(SegmentRead r) => (r as SegmentCut).failure?.code;

  test('a segment is fetched whole, checked and stripped', () async {
    final f = await fetcher();
    final r = await f.fetch(1, cancel: CancelToken());
    expect(r, isA<SegmentOk>());
    expect((r as SegmentOk).bytes, segmentBytes(1, strip: true));
    expect(up.requests.last.headers['cookie'], 'sid=1');
  });

  test('the expected tfdt is the one of that segment', () async {
    final f = await fetcher();
    // Segment 3 holds the timeline of segment 0: 30 s off, refused.
    up.put('/seg/3.m4s', segmentBytes(0));
    expect(codeOf(await f.fetch(3, cancel: CancelToken())), 'bad-answer');
    up.put('/seg/3.m4s', segmentBytes(3));
    expect(await f.fetch(3, cancel: CancelToken()), isA<SegmentOk>());
  });

  test('the cap is the slot size minus the free header', () async {
    final f = await fetcher(const ProxyLimits(maxSegmentBytes: 3000));
    // 4 frames of 1 500 B are over 3 000 B.
    expect(codeOf(await f.fetch(0, cancel: CancelToken())), 'bad-answer');
    up.put('/seg/0.m4s', segmentBytes(0, frames: 1));
    expect(await f.fetch(0, cancel: CancelToken()), isA<SegmentOk>());
  });

  test(
    'a refetch of another length is refused, the same length is not',
    () async {
      final f = await fetcher();
      expect(await f.fetch(2, cancel: CancelToken()), isA<SegmentOk>());
      expect(await f.fetch(2, cancel: CancelToken()), isA<SegmentOk>());
      up.put('/seg/2.m4s', segmentBytes(2, frames: 5));
      expect(codeOf(await f.fetch(2, cancel: CancelToken())), 'bad-answer');
      up.put('/seg/2.m4s', segmentBytes(2));
      expect(await f.fetch(2, cancel: CancelToken()), isA<SegmentOk>());
    },
  );

  test('playlist text, junk and a polyglot are bad answers', () async {
    final f = await fetcher();
    up.text('/seg/0.m4s', mediaText());
    expect(codeOf(await f.fetch(0, cancel: CancelToken())), 'bad-answer');
    up.put('/seg/0.m4s', utf8.encode('not an mp4 at all, just text'));
    expect(codeOf(await f.fetch(0, cancel: CancelToken())), 'bad-answer');
    up.put(
      '/seg/0.m4s',
      buildSegment(extra: [box('free', List.filled(16, 0))]),
    );
    expect(codeOf(await f.fetch(0, cancel: CancelToken())), 'bad-answer');
  });

  test('a 403 answers as the status failure and is not retried', () async {
    final f = await fetcher();
    up.answer('/seg/1.m4s', 403);
    expect(codeOf(await f.fetch(1, cancel: CancelToken())), 'http-403');
    expect(up.hits('/seg/1.m4s'), 1);
  });

  test('a 410 and a crafted segment are not retried', () async {
    final f = await fetcher();
    up.answer('/seg/1.m4s', 410);
    await f.fetch(1, cancel: CancelToken());
    expect(up.hits('/seg/1.m4s'), 1);
    up.text('/seg/2.m4s', mediaText());
    expect(codeOf(await f.fetch(2, cancel: CancelToken())), 'bad-answer');
    expect(up.hits('/seg/2.m4s'), 1);
  });

  test('503, a stall and a dial error are one request each', () async {
    final f = await fetcher(
      const ProxyLimits(
        stall: Duration(milliseconds: 200),
        demandBudget: Duration(seconds: 5),
      ),
    );
    gen = 3;
    up.failures['/seg/1.m4s'] = [503, 503];
    var taken = 0;
    final r503 = await f.fetch(
      1,
      cancel: CancelToken(),
      takeRequest: () => ++taken > 0,
    ) as SegmentCut;
    expect(r503.failure!.code, 'http-503');
    expect(r503.gen, 3);
    expect(up.hits('/seg/1.m4s'), 1);
    expect(taken, 1);
    up.failures.clear();
    up.stallAfter = 10;
    final stalled = await f.fetch(2, cancel: CancelToken()) as SegmentCut;
    expect(stalled.failure!.code, 'timeout');
    expect(stalled.gen, 3);
    expect(up.hits('/seg/2.m4s'), 1);
    up.stallAfter = null;
    up.sockets.refuseConnect = true;
    final dial = await f.fetch(0, cancel: CancelToken()) as SegmentCut;
    expect(dial.failure!.kind, RemoteFailureKind.offline);
    expect(dial.gen, 3);
    expect(up.sockets.refused, 1);
  });

  test('a fetch held across a swap keeps its generation and links', () async {
    final f = await fetcher();
    up.text('/g2/media.m3u8', mediaText(segments: 4));
    up.put('/g2/init.mp4', buildInit());
    for (var k = 0; k < 4; k++) {
      up.put('/g2/seg/$k.m4s', segmentBytes(k));
    }
    final old = flat;
    up.holds['/seg/1.m4s'] = Completer<void>();
    final held = f.fetch(1, cancel: CancelToken());
    await until(() => up.hits('/seg/1.m4s') == 1, what: 'the old request');
    // The swap: new links, new cookie, next generation.
    flat = okValue(
      await openFlat(const ProxyLimits(), '/g2/media.m3u8', 'new'),
    );
    gen = 2;
    up.answer('/seg/1.m4s', 403);
    up.holds['/seg/1.m4s']!.complete();
    final cut = await held as SegmentCut;
    expect(cut.gen, 1, reason: 'the generation it started with');
    expect(old, isNot(same(flat)));
    // The next fetch uses the new URI and the new cookie.
    expect(await f.fetch(1, cancel: CancelToken()), isA<SegmentOk>());
    expect(up.requests.last.path, '/g2/seg/1.m4s');
    expect(up.requests.last.headers['cookie'], 'new');
  });

  test(
    'a plugin update applies from the next fetch; a removal stops',
    () async {
      final f = await fetcher();
      expect(await f.fetch(0, cancel: CancelToken()), isA<SegmentOk>());
      site = streamOnlyView.site;
      up.put('/seg/1.m4s', segmentBytes(1));
      // The origin host is still allowed, so the update changes nothing here;
      // a segment on a host the install no longer declares is refused.
      flat = HlsFlat(
        layout: flat.layout,
        segmentUris: [
          for (var k = 0; k < 4; k++)
            Uri.parse('https://cdn.example.test/seg/$k.m4s'),
        ],
        origin: flat.origin,
        originHost: flat.originHost,
        mediaSequence: flat.mediaSequence,
      );
      final blocked = await f.fetch(1, cancel: CancelToken()) as SegmentCut;
      expect(blocked.failure!.code, 'blocked-host');
      final requests = up.requests.length;
      site = null;
      final gone = await f.fetch(2, cancel: CancelToken()) as SegmentCut;
      expect(gone.failure!.kind, RemoteFailureKind.sourceRemoved);
      expect(up.requests.length, requests, reason: 'no request without a site');
    },
  );

  test(
    'a held segment ends at the head limit, not the demand budget',
    () async {
      final f = await fetcher(
        const ProxyLimits(
          chunkHeadDeadline: Duration(milliseconds: 300),
          demandBudget: Duration(seconds: 30),
        ),
      );
      up.holds['/seg/1.m4s'] = Completer<void>();
      final took = Stopwatch()..start();
      expect(codeOf(await f.fetch(1, cancel: CancelToken())), 'timeout');
      expect(took.elapsed, lessThan(const Duration(seconds: 5)));
    },
  );

  test(
    'a refetch of another length is bad-answer, then size-changed',
    () async {
      final f = await fetcher();
      expect(await f.fetch(2, cancel: CancelToken()), isA<SegmentOk>());
      up.put('/seg/2.m4s', segmentBytes(2, frames: 5));
      expect(codeOf(await f.fetch(2, cancel: CancelToken())), 'bad-answer');
      gen = 2;
      expect(codeOf(await f.fetch(2, cancel: CancelToken())), 'size-changed');
      // The same length passes in both generations.
      up.put('/seg/2.m4s', segmentBytes(2));
      expect(await f.fetch(2, cancel: CancelToken()), isA<SegmentOk>());
    },
  );

  test('the cap is the slot size less 8, not only maxSegmentBytes', () async {
    final f = await fetcher();
    up.put('/seg/0.m4s', segmentBytes(0, frames: 452));
    expect(codeOf(await f.fetch(0, cancel: CancelToken())), 'bad-answer');
    up.put('/seg/0.m4s', segmentBytes(0, frames: 440));
    expect(await f.fetch(0, cancel: CancelToken()), isA<SegmentOk>());
  });

  test('an index outside the playlist is a silent cut', () async {
    final f = await fetcher();
    final r = await f.fetch(4, cancel: CancelToken());
    expect((r as SegmentCut).failure, isNull);
    expect(up.hits('/seg/4.m4s'), 0);
  });

  test('a cancel is a silent cut', () async {
    final f = await fetcher();
    final cancel = CancelToken()..cancel();
    final r = await f.fetch(1, cancel: cancel);
    expect(r, isA<SegmentCut>());
    expect((r as SegmentCut).failure, isNull);
  });

  test('the request budget stops the fetch', () async {
    final f = await fetcher();
    final r = await f.fetch(1, cancel: CancelToken(), takeRequest: () => false);
    expect(r, isA<SegmentCut>());
    expect((r as SegmentCut).failure, isNotNull);
  });

  group('AES-128 encrypted segments', () {
    final key = Uint8List.fromList([
      0x10,
      0x21,
      0x32,
      0x43,
      0x54,
      0x65,
      0x76,
      0x87,
      0x98,
      0xa9,
      0xba,
      0xcb,
      0xdc,
      0xed,
      0xfe,
      0x0f,
    ]);
    final explicitIv = Uint8List.fromList([
      0x00,
      0x11,
      0x22,
      0x33,
      0x44,
      0x55,
      0x66,
      0x77,
      0x88,
      0x99,
      0xaa,
      0xbb,
      0xcc,
      0xdd,
      0xee,
      0xff,
    ]);
    const domandCookie = 'domand_bid=niconico-test';

    Future<SegmentFetcher> openEncrypted({
      Uint8List? iv,
      int mediaSequence = 0,
      String keyPath = '/key',
      ProxyLimits limits = const ProxyLimits(),
      List<int> Function(int k)? plainSegment,
      SegmentDecryptor decrypt = decryptAes128Cbc,
      DecryptRunner? runDecrypt,
    }) async {
      mountEncryptedWorld(
        up,
        key: key,
        init: buildInit(),
        plainSegment: plainSegment ?? (k) => segmentBytes(k, strip: true),
        segments: 4,
        mediaSequence: mediaSequence,
        cookie: domandCookie,
        keyPath: keyPath,
        explicitIv: iv,
      );
      flat = okValue(await openFlat(limits, '/master.m3u8', domandCookie));
      gen = 1;
      site = testView.site;
      return SegmentFetcher(
        current: () => (flat: flat, gen: gen, site: site),
        refusal: (why) => failureOfRefusal(
          why,
          installId: testView.installId,
          sourceName: testView.name,
        ),
        client: up.client,
        limits: limits,
        clock: const SystemOpenClock(),
        decrypt: decrypt,
        runDecrypt: runDecrypt,
      );
    }

    void expectNoDecryptErrorLogsSince(int before) {
      expect(
        logs.messages
            .sublist(before)
            .where(
              (m) =>
                  m.contains('decrypt refused') || m.contains('decrypt failed'),
            ),
        isEmpty,
      );
    }

    test(
      'explicit IV decrypts, sends cookie to key host only, caches key on seek',
      () async {
        final f = await openEncrypted(iv: explicitIv);
        final first = await f.fetch(0, cancel: CancelToken());
        expect(first, isA<SegmentOk>());
        expect((first as SegmentOk).bytes, segmentBytes(0, strip: true));

        // Key request went to answer host with cookie; segment went to cdn host without cookie.
        final keyReq = up.requests.firstWhere((r) => r.path == '/key');
        expect(keyReq.headers['cookie'], domandCookie);
        final segReq = up.requests.firstWhere((r) => r.path == '/seg/0.m4s');
        expect(segReq.headers['cookie'], isNull);

        // Seek to middle segment: key is reused, no second key request.
        final mid = await f.fetch(2, cancel: CancelToken());
        expect(mid, isA<SegmentOk>());
        expect((mid as SegmentOk).bytes, segmentBytes(2, strip: true));
        expect(up.hits('/key'), 1);
      },
    );

    test('derived IV (mediaSequence + k) decrypts correctly', () async {
      final f = await openEncrypted(mediaSequence: 7);
      // Encrypt segment 3 with literal big-endian IV bytes for 7 + 3 = 10 (0x0a)
      // instead of relying on the fixture's own IV loop.
      final literalIv = Uint8List.fromList([
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0,
        0x0a,
      ]);
      up.put(
        '/seg/3.m4s',
        encryptAes128Cbc(key, literalIv, segmentBytes(3, strip: true)),
      );
      final r0 = await f.fetch(0, cancel: CancelToken());
      expect((r0 as SegmentOk).bytes, segmentBytes(0, strip: true));
      final r3 = await f.fetch(3, cancel: CancelToken());
      expect((r3 as SegmentOk).bytes, segmentBytes(3, strip: true));
      expect(up.hits('/key'), 1);
    });

    test('keyed segment fetch allows +16 bytes for PKCS7 padding over maxSegmentBytes', () async {
      // Stripped 1-frame segment with 1509-byte frame has a length that is a
      // multiple of 16, so PKCS7 adds a full 16-byte block and ciphertext is
      // exactly cap + 16.
      Uint8List alignedSegment(int k, {int frameBytes = 1509}) => buildSegment(
        tfdt: k * 441000,
        frames: 1,
        frameBytes: frameBytes,
        styp: false,
        sidx: false,
      );
      final plain = alignedSegment(0);
      expect(plain.length % 16, 0);

      final f = await openEncrypted(
        iv: explicitIv,
        limits: ProxyLimits(maxSegmentBytes: plain.length),
        plainSegment: alignedSegment,
      );
      expect(up.bodies['/seg/0.m4s']!.length, plain.length + 16);

      // Opposite case first (before /key is cached): ciphertext of cap + 32
      // exceeds fetchCap (cap + 16) and is rejected at the fetch stage without
      // fetching the key.
      final tooBig = alignedSegment(1, frameBytes: 1509 + 16);
      final tooBigCipher = encryptAes128Cbc(key, explicitIv, tooBig);
      expect(tooBigCipher.length, plain.length + 32);
      up.put('/seg/1.m4s', tooBigCipher);
      expect(codeOf(await f.fetch(1, cancel: CancelToken())), 'bad-answer');
      expect(
        up.requests.lastWhere((r) => r.path == '/seg/1.m4s').range,
        'bytes=0-${plain.length + 15}',
      );
      expect(up.hits('/key'), 0);

      final ok = await f.fetch(0, cancel: CancelToken());
      expect(ok, isA<SegmentOk>());
      expect((ok as SegmentOk).bytes, plain);
      expect(
        up.requests.lastWhere((r) => r.path == '/seg/0.m4s').range,
        'bytes=0-${plain.length + 15}',
      );
    });

    test('rotated key under the same URI is evicted on decrypt failure and refetched', () async {
      final f = await openEncrypted(iv: explicitIv);
      expect(await f.fetch(0, cancel: CancelToken()), isA<SegmentOk>());
      expect(up.hits('/key'), 1);

      // Server rotates the key under the same URI and encrypts segment 1 with key B.
      final keyB = Uint8List.fromList(List.generate(16, (i) => 0xB0 + i));
      up.put('/key', keyB);
      up.put(
        '/seg/1.m4s',
        encryptAes128Cbc(keyB, explicitIv, segmentBytes(1, strip: true)),
      );

      // First demand uses cached key A -> bad-answer and drops cached key.
      expect(codeOf(await f.fetch(1, cancel: CancelToken())), 'bad-answer');
      expect(up.hits('/key'), 1);

      // Next demand refetches /key (now key B) and succeeds.
      final retried = await f.fetch(1, cancel: CancelToken());
      expect(retried, isA<SegmentOk>());
      expect((retried as SegmentOk).bytes, segmentBytes(1, strip: true));
      expect(up.hits('/key'), 2);
    });

    test(
      'unexpected decrypt throw evicts the cached key for the next demand',
      () async {
        final f = await openEncrypted(
          iv: explicitIv,
          decrypt: _throwingDecryptor,
        );
        expect(codeOf(await f.fetch(0, cancel: CancelToken())), 'bad-answer');
        expect(up.hits('/key'), 1);

        expect(codeOf(await f.fetch(0, cancel: CancelToken())), 'bad-answer');
        expect(up.hits('/key'), 2);
      },
    );

    test('post-decrypt segment check failure evicts the cached key for the next demand', () async {
      final f = await openEncrypted(iv: explicitIv);
      // Correctly padded, decryptable under key, but not a valid fMP4 segment.
      up.put(
        '/seg/0.m4s',
        encryptAes128Cbc(key, explicitIv, utf8.encode('not an mp4 box at all')),
      );
      expect(codeOf(await f.fetch(0, cancel: CancelToken())), 'bad-answer');
      expect(up.hits('/key'), 1);

      final ok = await f.fetch(1, cancel: CancelToken());
      expect(ok, isA<SegmentOk>());
      expect((ok as SegmentOk).bytes, segmentBytes(1, strip: true));
      expect(up.hits('/key'), 2);
    });

    test('segment decryption runs off the main isolate', () async {
      _decryptMarkerOnMainIsolate = false;
      final f = await openEncrypted(iv: explicitIv, decrypt: _markingDecryptor);
      final res = await f.fetch(0, cancel: CancelToken());
      expect(res, isA<SegmentOk>());
      expect((res as SegmentOk).bytes, segmentBytes(0, strip: true));
      expect(_decryptMarkerOnMainIsolate, isFalse);
    });

    test('cancelling while decrypt runs returns a silent cut even if decrypt succeeds', () async {
      final decryptStarted = Completer<void>();
      final releaseDecrypt = Completer<void>();
      final f = await openEncrypted(
        runDecrypt: (decrypt, k, iv, data) async {
          if (iv[15] == 0) {
            decryptStarted.complete();
            await releaseDecrypt.future;
          }
          return decrypt(k, iv, data);
        },
      );
      // Warm the key cache on fast segment 1 so segment 0 reaches decrypt
      // immediately after fetching its body.
      expect(await f.fetch(1, cancel: CancelToken()), isA<SegmentOk>());
      expect(up.hits('/key'), 1);

      final cancel = CancelToken();
      var done = false;
      final pending = f.fetch(0, cancel: cancel).whenComplete(() {
        done = true;
      });
      await decryptStarted.future;
      expect(done, isFalse, reason: 'decrypt must still be running');

      cancel.cancel();
      releaseDecrypt.complete();
      final res = await pending;
      expect(res, isA<SegmentCut>());
      expect((res as SegmentCut).failure, isNull);
    });

    test('late decrypt failure does not evict a newer cached key', () async {
      final decryptStarted = Completer<void>();
      final releaseDecrypt = Completer<void>();
      final f = await openEncrypted(
        runDecrypt: (decrypt, k, iv, data) async {
          if (iv[15] == 0) {
            decryptStarted.complete();
            await releaseDecrypt.future;
            throw const FlatRefusal(FlatRefusalKind.invalid);
          }
          if (iv[15] == 1) {
            throw const FlatRefusal(FlatRefusalKind.invalid);
          }
          return decrypt(k, iv, data);
        },
      );
      final key2 = Uint8List.fromList(List.generate(16, (i) => 0xC0 + i));
      up.put(
        '/seg/2.m4s',
        encryptAes128Cbc(key2, hlsIv(2), segmentBytes(2, strip: true)),
      );
      up.put(
        '/seg/3.m4s',
        encryptAes128Cbc(key2, hlsIv(3), segmentBytes(3, strip: true)),
      );

      var aDone = false;
      final pendingA = f.fetch(0, cancel: CancelToken()).whenComplete(() {
        aDone = true;
      });
      await decryptStarted.future;
      expect(up.hits('/key'), 1);

      // Segment B fails fast and evicts the initial key.
      expect(codeOf(await f.fetch(1, cancel: CancelToken())), 'bad-answer');
      expect(up.hits('/key'), 1);

      // Segment C refetches the rotated key and succeeds.
      up.put('/key', key2);
      final resC = await f.fetch(2, cancel: CancelToken());
      expect(resC, isA<SegmentOk>());
      expect((resC as SegmentOk).bytes, segmentBytes(2, strip: true));
      expect(up.hits('/key'), 2);
      expect(aDone, isFalse, reason: 'segment A must still be decrypting');

      // Segment A finishes late with bad-answer but keeps key2 cached.
      releaseDecrypt.complete();
      expect(codeOf(await pendingA), 'bad-answer');

      final resD = await f.fetch(3, cancel: CancelToken());
      expect(resD, isA<SegmentOk>());
      expect((resD as SegmentOk).bytes, segmentBytes(3, strip: true));
      expect(up.hits('/key'), 2);
    });

    test('cancelled late decrypt failure returns silent cut and does not evict a newer cached key', () async {
      final decryptStarted = Completer<void>();
      final releaseDecrypt = Completer<void>();
      final f = await openEncrypted(
        runDecrypt: (decrypt, k, iv, data) async {
          if (iv[15] == 0) {
            decryptStarted.complete();
            await releaseDecrypt.future;
            throw const FlatRefusal(FlatRefusalKind.invalid);
          }
          if (iv[15] == 1) {
            throw const FlatRefusal(FlatRefusalKind.invalid);
          }
          return decrypt(k, iv, data);
        },
      );
      final key2 = Uint8List.fromList(List.generate(16, (i) => 0xD0 + i));
      up.put(
        '/seg/2.m4s',
        encryptAes128Cbc(key2, hlsIv(2), segmentBytes(2, strip: true)),
      );
      up.put(
        '/seg/3.m4s',
        encryptAes128Cbc(key2, hlsIv(3), segmentBytes(3, strip: true)),
      );

      final cancelA = CancelToken();
      var aDone = false;
      final pendingA = f.fetch(0, cancel: cancelA).whenComplete(() {
        aDone = true;
      });
      await decryptStarted.future;
      expect(up.hits('/key'), 1);

      expect(codeOf(await f.fetch(1, cancel: CancelToken())), 'bad-answer');
      expect(up.hits('/key'), 1);

      up.put('/key', key2);
      final resC = await f.fetch(2, cancel: CancelToken());
      expect(resC, isA<SegmentOk>());
      expect((resC as SegmentOk).bytes, segmentBytes(2, strip: true));
      expect(up.hits('/key'), 2);
      expect(aDone, isFalse, reason: 'segment A must still be decrypting');

      final logsBeforeCancel = logs.messages.length;
      cancelA.cancel();
      releaseDecrypt.complete();
      final resA = await pendingA;
      expect(resA, isA<SegmentCut>());
      expect((resA as SegmentCut).failure, isNull);
      expectNoDecryptErrorLogsSince(logsBeforeCancel);

      final resD = await f.fetch(3, cancel: CancelToken());
      expect(resD, isA<SegmentOk>());
      expect((resD as SegmentOk).bytes, segmentBytes(3, strip: true));
      expect(up.hits('/key'), 2);
    });

    test('cancelled decrypt failure or throw returns silent cut without evicting the current key', () async {
      final started0 = Completer<void>();
      final release0 = Completer<void>();
      final started1 = Completer<void>();
      final release1 = Completer<void>();
      final f = await openEncrypted(
        runDecrypt: (decrypt, k, iv, data) async {
          if (iv[15] == 0) {
            started0.complete();
            await release0.future;
            throw const FlatRefusal(FlatRefusalKind.invalid);
          }
          if (iv[15] == 1) {
            started1.complete();
            await release1.future;
            throw StateError('late boom');
          }
          return decrypt(k, iv, data);
        },
      );
      expect(await f.fetch(2, cancel: CancelToken()), isA<SegmentOk>());
      expect(up.hits('/key'), 1);

      // Refusal path while cancelled.
      final cancel0 = CancelToken();
      var done0 = false;
      final pending0 = f.fetch(0, cancel: cancel0).whenComplete(() {
        done0 = true;
      });
      await started0.future;
      expect(done0, isFalse);
      final logsBeforeCancel0 = logs.messages.length;
      cancel0.cancel();
      release0.complete();
      final res0 = await pending0;
      expect(res0, isA<SegmentCut>());
      expect((res0 as SegmentCut).failure, isNull);
      expectNoDecryptErrorLogsSince(logsBeforeCancel0);

      expect(await f.fetch(3, cancel: CancelToken()), isA<SegmentOk>());
      expect(up.hits('/key'), 1);

      // Unexpected throw path while cancelled.
      final cancel1 = CancelToken();
      var done1 = false;
      final pending1 = f.fetch(1, cancel: cancel1).whenComplete(() {
        done1 = true;
      });
      await started1.future;
      expect(done1, isFalse);
      final logsBeforeCancel1 = logs.messages.length;
      cancel1.cancel();
      release1.complete();
      final res1 = await pending1;
      expect(res1, isA<SegmentCut>());
      expect((res1 as SegmentCut).failure, isNull);
      expectNoDecryptErrorLogsSince(logsBeforeCancel1);

      expect(await f.fetch(3, cancel: CancelToken()), isA<SegmentOk>());
      expect(up.hits('/key'), 1);
    });

    test('a wrong key produces a bad-answer cut', () async {
      final f = await openEncrypted(iv: explicitIv);
      // Serve 16 different bytes as the key.
      up.put('/key', Uint8List.fromList(List.filled(16, 0x55)));
      final r = await f.fetch(0, cancel: CancelToken());
      expect(codeOf(r), 'bad-answer');
    });

    test('a key 403 produces an http-403 cut', () async {
      final f = await openEncrypted(iv: explicitIv);
      up.answer('/key', 403);
      final r = await f.fetch(0, cancel: CancelToken());
      expect(codeOf(r), 'http-403');
    });

    test(
      'after a refresh with a new key URI, the new key is fetched',
      () async {
        final f = await openEncrypted(iv: explicitIv, keyPath: '/key-v1');
        expect(await f.fetch(0, cancel: CancelToken()), isA<SegmentOk>());
        expect(up.hits('/key-v1'), 1);

        final key2 = Uint8List.fromList(List.generate(16, (i) => 0xA0 + i));
        mountEncryptedWorld(
          up,
          key: key2,
          init: buildInit(),
          plainSegment: (k) => segmentBytes(k),
          segments: 4,
          cookie: domandCookie,
          keyPath: '/key-v2',
          explicitIv: explicitIv,
        );
        flat = okValue(
          await openFlat(const ProxyLimits(), '/master.m3u8', domandCookie),
        );
        gen = 2;

        final r = await f.fetch(1, cancel: CancelToken());
        expect((r as SegmentOk).bytes, segmentBytes(1, strip: true));
        expect(up.hits('/key-v2'), 1);
      },
    );
  });
}
