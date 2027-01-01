import 'dart:async';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/media_sniff.dart';
import 'package:hilody/src/playback/data/stream_proxy/playthrough.dart';
import 'package:hilody/src/playback/data/stream_proxy/proxy_limits.dart';
import 'package:hilody/src/playback/data/remote_open_coordinator.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import 'support/proxy_world.dart';
import 'support/sniff_bytes.dart';

import '../../support/async_settle.dart';

void main() {
  late ProxyWorld w;

  tearDown(() => w.close());

  void expectRefused(Uri u, String code) {
    final f = w.failureOf(u);
    expect(f?.kind, RemoteFailureKind.track);
    expect(f?.code, code);
    expect(f?.installId, w.installId);
  }

  group('hostile bodies', () {
    test('a dribbled body with a playlist later is refused', () async {
      w = await ProxyWorld.start(
        body: concat([mpegFrameHeader, zeros(200), m3uText(), zeros(4000)]),
      );
      w.fixture.piece = 4;
      final u = w.url();
      expect(await w.open(u), isNull);
      expectRefused(u, 'format-unsupported');
      expect(w.playthroughs.count, 0);
    });

    test('an ID3 tag hiding a playlist is refused', () async {
      w = await ProxyWorld.start(
        body: concat([id3Tag(100, body: text('#EXTM3U')), mp3Stream(4000)]),
      );
      final u = w.url();
      expect(await w.open(u), isNull);
      expectRefused(u, 'format-unsupported');
    });

    test('an ID3 tag longer than the first chunks still opens', () async {
      w = await ProxyWorld.start(
        body: concat([id3Tag(10000), mp3Stream(8000)]),
        limits: const ProxyLimits(
          chunkBytes: 4096,
          readBytes: 1024,
          markerScan: 1024,
          maxTagBytes: 16384,
          minChunkProgress: 100,
        ),
      );
      final u = w.url();
      expect(await w.open(u), isNotNull);
      expect(w.failureOf(u), isNull);
    });

    test('a padded tag read in small pieces is scanned once', () async {
      final head = concat([id3Tag(200000), zeros(50000)]);
      final body = concat([head, mp3Stream(70000)]);
      w = await ProxyWorld.start(body: body, limits: const ProxyLimits());
      w.fixture.piece = 1400;
      PlaylistScan.scannedBytes = 0;
      expect(await w.open(w.url()), isNotNull);
      // Every read byte once; the overlap between two scans is a few bytes.
      expect(PlaylistScan.scannedBytes, lessThan(body.length + 1000));
    });

    test(
      'a tag running over several chunks is not scanned per chunk',
      () async {
        final body = concat([id3Tag(100000), mp3Stream(8000)]);
        w = await ProxyWorld.start(
          body: body,
          limits: const ProxyLimits(
            chunkBytes: 4096,
            readBytes: 1024,
            markerScan: 1024,
            maxTagBytes: 1 << 20,
            minChunkProgress: 100,
          ),
        );
        PlaylistScan.scannedBytes = 0;
        expect(await w.open(w.url()), isNotNull);
        expect(PlaylistScan.scannedBytes, lessThan(body.length + 1000));
      },
    );

    test('an ID3 tag over the cap is refused', () async {
      w = await ProxyWorld.start(body: concat([id3Tag(3000), mp3Stream(8000)]));
      final u = w.url();
      expect(await w.open(u), isNull);
      expectRefused(u, 'format-unsupported');
    });
  });

  group('upstream failures', () {
    test('403 on the first chunk and on the fresh retry is http-403', () async {
      w = await ProxyWorld.start();
      w.fixture
        ..status(0, 403)
        ..status(1, 403);
      final u = w.url();
      expect(await w.open(u), isNull);
      expectRefused(u, 'http-403');
    });

    test('a name that does not resolve is offline', () async {
      w = await ProxyWorld.start();
      w.scriptStream(url: 'https://missing.example.test/a.mp3');
      final u = w.url();
      expect(await w.open(u), isNull);
      expect(w.failureOf(u)?.kind, RemoteFailureKind.offline);
    });

    test('a url with user info is never requested', () async {
      w = await ProxyWorld.start();
      w.scriptStream(url: 'https://me:pw@cdn.example.test/a.mp3');
      final u = w.url();
      expect(await w.open(u), isNull);
      // Dropped while the script answer is read: no proxy refusal code.
      expect(w.failureOf(u)?.kind, RemoteFailureKind.track);
      expect(w.fixture.requests, isEmpty);
    });

    test('a body that stalls mid-sniff is busy timeout', () async {
      w = await ProxyWorld.start(
        limits: const ProxyLimits(
          chunkBytes: 4096,
          readBytes: 1024,
          markerScan: 1024,
          maxTagBytes: 2048,
          minChunkProgress: 100,
          gateReuse: Duration.zero,
          stall: Duration(milliseconds: 100),
        ),
      );
      w.fixture.stallAfter = 300;
      final u = w.url();
      expect(await w.open(u), isNull);
      expect(w.failureOf(u)?.kind, RemoteFailureKind.busy);
      expect(w.failureOf(u)?.code, 'timeout');
      await until(() => w.dialer.openSockets == 0);
    });

    test('a trickle is cut by the open deadline', () async {
      w = await ProxyWorld.start(
        body: mp3Stream(6000),
        clock: const SystemOpenClock(),
        limits: const ProxyLimits(
          chunkBytes: 4096,
          readBytes: 1024,
          markerScan: 1024,
          maxTagBytes: 2048,
          minChunkProgress: 100,
          gateReuse: Duration.zero,
          openDeadline: Duration(milliseconds: 200),
        ),
      );
      w.fixture
        ..piece = 100
        ..pauseBetweenPieces = const Duration(milliseconds: 60);
      final u = w.url();
      final clock = Stopwatch()..start();
      expect(await w.open(u), isNull);
      expect(clock.elapsed, lessThan(const Duration(seconds: 5)));
      expect(w.failureOf(u)?.kind, RemoteFailureKind.busy);
      expect(w.failureOf(u)?.code, 'timeout');
      await until(() => w.dialer.openSockets == 0);
      expect(w.playthroughs.count, 0);
    });

    test('a held first chunk ends at the open deadline', () async {
      w = await ProxyWorld.start();
      w.fixture.holdHead = Completer();
      final u = w.url();
      final result = w.open(u);
      await until(() => w.fixture.requests.isNotEmpty);
      w.manual.advance(const Duration(seconds: 41));
      expect(await result, isNull);
      expect(w.failureOf(u)?.kind, RemoteFailureKind.busy);
      expect(w.failureOf(u)?.code, 'timeout');
      await until(() => w.dialer.openSockets == 0);
      expect(w.playthroughs.count, 0);
    });

    test('a plugin that never answers ends at the open deadline', () async {
      w = await ProxyWorld.start();
      w.runner.blockUntilCancelled(w.installId, 'music.stream');
      final u = w.url();
      final result = w.open(u);
      await until(() => w.runner.calls.isNotEmpty);
      w.manual.advance(const Duration(seconds: 41));
      expect(await result, isNull);
      expect(w.failureOf(u)?.code, 'timeout');
      expect(w.runner.cancelled, hasLength(1));
    });
  });

  group('cleanup', () {
    test('the head is released after headKeep, the digest stays', () async {
      w = await ProxyWorld.start();
      final u = w.url();
      await w.open(u);
      final p = w.playthroughs.lookup(w.key(u))!;
      final length = p.headLength;
      final bytes = p.head!.sublist(0);
      expect(length, greaterThan(0));
      w.manual.advance(const Duration(seconds: 61));
      expect(p.head, isNull);
      expect(p.headLength, length);
      expect(await p.headMatches(bytes), isTrue);
      bytes[0] ^= 1;
      expect(await p.headMatches(bytes), isFalse);
    });

    test('hashing a large head lets the event loop run', () async {
      w = await ProxyWorld.start();
      final bytes = Uint8List(2 * 1024 * 1024)..[7] = 1;
      var ticked = false;
      Timer.run(() => ticked = true);
      final digest = await headDigestOf(bytes);
      expect(ticked, isTrue);
      expect(digest, sha256.convert(bytes));
    });

    test('close leaves no timer and no open connection', () async {
      w = await ProxyWorld.start();
      final u = w.url();
      await w.open(u);
      final held = Completer<void>();
      w.playthroughs.lookup(w.key(u))!.trackBody(held.complete);
      w.playthroughs.close();
      expect(held.isCompleted, isTrue);
      expect(w.playthroughs.count, 0);
      expect(w.manual.pendingTimers, 0);
      await until(() => w.dialer.openSockets == 0);
    });

    test(
      'a failed open is discarded and the next call starts afresh',
      () async {
        w = await ProxyWorld.start();
        w.fixture
          ..status(0, 403)
          ..status(1, 403);
        final u = w.url();
        expect(await w.open(u), isNull);
        expect(w.playthroughs.count, 0);
        expect((await w.open(u))?.format, 'mp3');
        expect(w.failureOf(u), isNull);
      },
    );
  });
}
