import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/stream_proxy/media_sniff.dart';
import 'package:hilody/src/online/data/proxy/playthroughs.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import 'support/proxy_world.dart';
import 'support/sniff_bytes.dart';

import '../../support/async_settle.dart';

void main() {
  late ProxyWorld w;

  Future<void> start([dynamic body]) async {
    w = await ProxyWorld.start(body: body);
  }

  tearDown(() => w.close());

  group('formats and sharing', () {
    test('mp3, mov and matroska come from the bytes', () async {
      for (final (body, format) in [
        (mp3Stream(10000), 'mp3'),
        (concat([ftyp(32), zeros(9000)]), 'mov'),
        (concat([ebml(), zeros(9000)]), 'matroska'),
      ]) {
        await start(body);
        final options = await w.open(w.url());
        expect(options?.format, format);
        await w.close();
      }
      await start();
    });

    test('the sniff wins over the mime type', () async {
      await start();
      w.scriptStream(mime: 'audio/mp4');
      expect((await w.open(w.url()))?.format, 'mp3');
    });

    test('two concurrent calls share one run and one request', () async {
      await start();
      final u = w.url();
      final both = await Future.wait([w.open(u), w.open(u)]);
      expect(both.map((o) => o?.format), ['mp3', 'mp3']);
      expect(w.runner.callsOf(w.installId, 'music.stream'), 1);
      expect(w.fixture.requests, hasLength(1));
      expect(w.playthroughs.lookup(w.key(u))!.refs, 2);
    });

    test('the open sets the head, digest and total', () async {
      await start();
      final u = w.url();
      await w.open(u);
      final p = w.playthroughs.lookup(w.key(u))!;
      expect(p.total, 10000);
      expect(p.head!.length, p.headLength);
      final head = mp3Stream(10000).sublist(0, p.headLength);
      expect(await p.headMatches(head), isTrue);
      expect(contentTypeOf(p.format!), 'audio/mpeg');
    });

    test('the same ref gives the same url', () async {
      await start();
      expect(w.url(), w.url());
    });
  });

  group('abandon and refcount', () {
    test('the only waiter abandons: run cancelled, socket closed', () async {
      await start();
      w.runner.blockUntilCancelled(w.installId, 'music.stream');
      final abandon = Completer<void>();
      final u = w.url();
      final result = w.open(u, abandon);
      await until(() => w.runner.calls.isNotEmpty);
      abandon.complete();
      expect(await result, isNull);
      expect(w.runner.cancelled, hasLength(1));
      expect(w.failureOf(u), isNull);
      expect(w.playthroughs.count, 0);
    });

    test(
      'abandoning while the first chunk is held closes the socket',
      () async {
        await start();
        w.fixture.holdHead = Completer();
        final abandon = Completer<void>();
        final u = w.url();
        final result = w.open(u, abandon);
        await until(() => w.fixture.requests.isNotEmpty);
        abandon.complete();
        expect(await result, isNull);
        await until(() => w.dialer.openSockets == 0);
        expect(w.failureOf(u), isNull);
        expect(w.playthroughs.count, 0);
      },
    );

    test(
      'abandoning one of two waiters leaves the other its options',
      () async {
        await start();
        w.fixture.holdHead = Completer();
        final first = Completer<void>();
        final u = w.url();
        final a = w.open(u, first);
        final b = w.open(u);
        await until(() => w.fixture.requests.isNotEmpty);
        first.complete();
        expect(await a, isNull);
        w.fixture.holdHead!.complete();
        expect((await b)?.format, 'mp3');
        expect(w.runner.callsOf(w.installId, 'music.stream'), 1);
      },
    );

    test(
      'two completed calls: abandoning the first keeps it servable',
      () async {
        await start();
        final u = w.url();
        final first = Completer<void>();
        final second = Completer<void>();
        await w.open(u, first);
        await w.open(u, second);
        final p = w.playthroughs.lookup(w.key(u))!;
        expect(p.refs, 2);
        first.complete();
        await pumpEventQueue();
        expect(p.refs, 1);
        expect(await w.playthroughs.servableNow(w.key(u)), isTrue);
        second.complete();
        await pumpEventQueue();
        expect(p.refs, 0);
        expect(p.ended, isTrue);
        expect(await w.playthroughs.servableNow(w.key(u)), isFalse);
        expect(w.failureOf(u), isNull);
        expect(w.playthroughs.count, 0);
      },
    );

    test('a GET before any options is not servable', () async {
      await start();
      expect(await w.playthroughs.servableNow(w.key(w.url())), isFalse);
    });

    test('an adopted old result stays served', () async {
      await start();
      final u = w.url();
      await w.open(u);
      w.manual.advance(const Duration(minutes: 5));
      expect(await w.playthroughs.servableNow(w.key(u)), isTrue);
      expect(w.playthroughs.lookup(w.key(u))!.head, isNull);
    });

    test('a drop leaves refs at zero once the calls are abandoned', () async {
      await start();
      final u = w.url();
      final abandon = Completer<void>();
      await w.open(u, abandon);
      final p = w.playthroughs.lookup(w.key(u))!;
      await w.remove();
      expect(w.playthroughs.count, 0);
      abandon.complete();
      await pumpEventQueue();
      expect(p.refs, 0);
    });

    test('a joiner after a completed call counts a second ref', () async {
      await start();
      final u = w.url();
      await w.open(u);
      final joined = await w.open(u);
      expect(joined, isA<RemoteOpenOptions>());
      expect(w.fixture.requests, hasLength(1));
    });
  });
}
