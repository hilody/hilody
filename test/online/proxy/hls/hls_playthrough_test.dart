import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:logging/logging.dart';
import 'package:kanaru/src/online/data/proxy/hls/flat_layout.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';

import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import 'support/hls_fixtures.dart';
import 'support/hls_rig.dart';

void main() {
  late HlsRig rig;
  final logs = RigLogs();
  setUp(logs.start);
  tearDown(() async {
    await rig.close();
    await logs.stopAndCheckToken(rig.w.token.value);
  });

  Future<(Uri, FlatLayout)> open({int segments = 4}) async {
    rig = await HlsRig.start(segments: segments);
    final u = await rig.opened();
    return (u, rig.w.playthroughs.lookup(rig.w.key(u))!.hls!.layout);
  }

  test('HEAD answers the flat total as audio/mp4', () async {
    final (u, l) = await open();
    final a = await rig.get(u, method: 'HEAD');
    expect(a.status, 200);
    expect(a.headers['content-length'], '${l.total}');
    expect(a.headers['content-type'], 'audio/mp4');
    expect(a.headers['accept-ranges'], 'bytes');
  });

  test('an open range answers 206 with the bytes of the layout', () async {
    final (u, l) = await open(segments: 3);
    final a = await rig.get(u, range: 'bytes=${l.slotStart(1)}-');
    expect(a.status, 206);
    expect(
      a.headers['content-range'],
      'bytes ${l.slotStart(1)}-${l.total - 1}/${l.total}',
    );
    expect(a.cut, isFalse);
    expect(a.body.length, l.total - l.slotStart(1));
    expect(
      a.body.sublist(0, 8),
      Uint8List.sublistView(segmentBytes(1, strip: true), 0, 8),
    );
  });

  test(
    'segment 0 is fetched at open, a GET at 0 does not fetch it again',
    () async {
      final (u, l) = await open();
      await until(() => rig.up.hits('/seg/0.m4s') == 1);
      expect(
        rig.up.requests.where((r) => r.path.startsWith('/seg/')),
        hasLength(1),
      );
      final a = await rig.get(u, range: 'bytes=0-${l.slotStart(1) - 1}');
      expect(a.cut, isFalse);
      expect(rig.up.hits('/seg/0.m4s'), 1);
    },
  );

  test('the playlist, then the init, then the first segment', () async {
    final (u, l) = await open();
    await rig.get(u, range: 'bytes=0-${l.slotStart(1) - 1}');
    expect(rig.paths.take(3), ['/media.m3u8', '/init.mp4', '/seg/0.m4s']);
  });

  test('a crafted segment ends the body short with a track failure', () async {
    final (u, l) = await open();
    rig.up.text(
      '/seg/2.m4s',
      '#EXTM3U\n#EXTINF:10,\nhttps://evil.example.org/x\n',
    );
    final a = await rig.get(u, range: 'bytes=${l.slotStart(1)}-');
    expect(a.cut, isTrue);
    expect(a.body.length, l.slotSizeOf(1));
    final f = rig.w.failureOf(u)!;
    expect(f.code, 'bad-answer');
    expect(f.kind, RemoteFailureKind.track);
    expect(
      rig.up.requests.map((r) => r.path).toSet().difference({
        '/media.m3u8',
        '/init.mp4',
        '/seg/0.m4s', // fetched at open
        '/seg/1.m4s',
        '/seg/2.m4s',
        '/seg/3.m4s',
      }),
      isEmpty,
    );
  });

  test('an open and a seek log their timing without any URL', () async {
    final (u, l) = await open(segments: 6);
    await rig.get(u, range: 'bytes=0-${l.slotStart(1) - 1}');
    await rig.get(u, range: 'bytes=${l.slotStart(4)}-${l.slotStart(4) + 99}');
    final lines = timingLines(logs.messages);
    for (final pattern in [
      r'^hls timing resolve \d+ ms$',
      r'^hls timing media \d+ ms \(6 seg\)$',
      r'^hls timing init \d+ ms$',
      r'^hls timing segment 0 ready \d+ ms$',
      r'^hls timing first byte \d+ ms$',
      r'^hls timing seek slot 4 ready \d+ ms$',
      r'^hls timing seek slot 4 byte \d+ ms$',
    ]) {
      expect(
        lines.where(RegExp(pattern).hasMatch),
        hasLength(1),
        reason: '$pattern in $lines',
      );
    }
    expect(
      logs.messages,
      contains('hls uri raw-equal media=n/a init=true seg=true'),
    );
    for (final line in lines) {
      expect(line, isNot(contains('http')));
      expect(line, isNot(contains('example')));
      expect(line, isNot(contains('/')));
    }
  });

  test(
    'only a jump logs a seek at INFO; read-ahead slots log at FINE',
    () async {
      final (u, l) = await open(segments: 6);
      for (final k in [0, 1, 4]) {
        await rig.get(
          u,
          range: 'bytes=${l.slotStart(k)}-${l.slotStart(k) + 99}',
        );
      }
      bool info(String text) => logs.records.any(
        (r) => r.level >= Level.INFO && r.message.startsWith(text),
      );
      expect(info('hls timing seek slot 4 ready'), isTrue);
      expect(info('hls timing seek slot 1'), isFalse);
      expect(info('hls timing next slot'), isFalse);
      expect(
        logs.records.any(
          (r) => r.message.startsWith('hls timing next slot 1 ready'),
        ),
        isTrue,
        reason: 'kept at FINE',
      );
    },
  );

  test('a master playlist logs its own timing line', () async {
    rig = await HlsRig.start();
    rig.up.text('/media.m3u8', masterText());
    rig.up.text('/audio.m3u8', mediaText(segments: 4));
    expect(await rig.w.open(rig.url()), isNotNull);
    final lines = timingLines(logs.messages);
    expect(
      lines.where(RegExp(r'^hls timing master \d+ ms$').hasMatch),
      hasLength(1),
    );
    expect(
      lines.where(RegExp(r'^hls timing media \d+ ms \(4 seg\)$').hasMatch),
      hasLength(1),
    );
  });

  test('50 cycles of opening slot k + 1 then closing slot k: no cut', () async {
    final (u, l) = await open(segments: 60);
    var refused = 0;
    Future<StreamIterator<List<int>>> body(int k) async {
      final request = await rig.client.getUrl(u);
      request.headers.set('range', 'bytes=${l.slotStart(k)}-');
      final response = await request.close();
      if (response.statusCode == HttpStatus.serviceUnavailable) {
        refused++;
        await response.drain<void>();
        throw StateError('refused');
      }
      final it = StreamIterator(response);
      expect(await it.moveNext(), isTrue);
      return it;
    }

    var prev = await body(0);
    for (var k = 1; k <= 50; k++) {
      StreamIterator<List<int>>? next;
      for (var tries = 0; tries < 50 && next == null; tries++) {
        try {
          next = await body(k);
        } on StateError {
          // reuse-ok: test-real-sleep: setup: retries the next body until the proxy has released the previous connection; no signal from the rig
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }
      await prev.cancel();
      expect(next, isNotNull, reason: 'cycle $k never got a body');
      prev = next!;
    }
    await prev.cancel();
    // ignore: avoid_print
    print('[online-hls] 503 answers over 50 cycles: $refused');
    expect(rig.w.cuts, isEmpty);
    expect(rig.w.failureOf(u), isNull);
  }, timeout: const Timeout(Duration(seconds: 60)));
}
