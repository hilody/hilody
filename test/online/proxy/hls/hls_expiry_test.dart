import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/online/data/proxy/plugin_playthrough.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import '../../../playback/support/manual_open_clock.dart';
import '../../../support/async_settle.dart';
import '../support/rig_checks.dart';
import 'support/hls_expiry_rig.dart';
import 'support/hls_fixtures.dart' show mediaText;
import 'support/hls_pump_support.dart';
import 'support/hls_rig.dart';

const _segments = 6;

/// A signed HLS link that expires mid-song: the 403 of a segment, or the
/// answer near its expiry, renews the links and the song plays on.
void main() {
  late HlsRig rig;
  late ManualOpenClock clock;
  late Uri u;
  late Playthrough p;
  final logs = RigLogs();

  setUp(logs.start);
  tearDown(() async {
    await rig.close();
    await logs.stopAndCheckToken(rig.w.token.value);
  });

  int expiryInTenMinutes() =>
      clock.now().add(const Duration(minutes: 10)).millisecondsSinceEpoch;

  /// Starts the rig; [segments] of the first links, `/g2/` served with
  /// [moved] segments, the plugin moving there on `fresh`.
  Future<void> start({
    int segments = _segments,
    int moved = _segments,
    List<String> dirs = const ['/g2'],
    bool expiry = false,
  }) async {
    clock = ManualOpenClock();
    rig = await HlsRig.start(
      segments: segments,
      limits: hlsManualLimits,
      clock: clock,
    );
    for (final dir in dirs) {
      rig.serveGeneration(dir, segments: moved);
    }
    rig.freshMoves(dirs, expiresAtMs: expiry ? expiryInTenMinutes : null);
  }

  Future<void> opened() async {
    u = await rig.opened();
    p = rig.w.playthroughs.lookup(rig.w.key(u))!;
  }

  void forbidden(Iterable<int> slots) {
    for (final k in slots) {
      rig.up.answer('/seg/$k.m4s', 403);
    }
  }

  /// The bytes of slots [from]..[to], with the header when [from] is 0.
  Uint8List expected(int from, int to) {
    final l = layoutFor(rig, u);
    final out = BytesBuilder(copy: false);
    if (from == 0) out.add(l.header);
    for (var k = from; k <= to; k++) {
      out.add(slotFor(l, k));
    }
    return out.takeBytes();
  }

  /// Slots [from]..[to] as one body, driven through its backoff waits.
  Future<({Uint8List bytes, bool cut})> body(int from, int to) {
    final l = layoutFor(rig, u);
    final start = from == 0 ? 0 : l.slotStart(from);
    return drainOnWaits(
      pumpFor(rig, u, start, l.slotStart(to + 1) - 1),
      clock,
      logs,
      rig.w.limits,
    );
  }

  Future<void> reloadHeld(String path) =>
      until(() => rig.up.hits(path) == 1, what: 'the reload to reach $path');

  test('links that 403 from segment 2 on: the body is whole', () async {
    await start(segments: 4, moved: 4);
    forbidden([2, 3]);
    await opened();
    final r = await body(0, 3);
    expect(r.cut, isFalse);
    expect(r.bytes, expected(0, 3));
    expect(rig.freshRuns, 1);
    expect(rig.up.hits('/g2/media.m3u8'), 1);
    expect(rig.up.hits('/g2/init.mp4'), 1);
    expect(rig.up.hits('/g2/seg/0.m4s') + rig.up.hits('/g2/seg/1.m4s'), 0);
    expect(rig.up.hits('/g2/seg/2.m4s'), 1);
    expect(rig.up.hits('/g2/seg/3.m4s'), 1);
    expect(rig.w.failureOf(u), isNull);
    expect(p.answerGen, 2);
  });

  group('the prefetch meets the 403 first', () {
    test('and the demand joins it: one old request, one refresh', () async {
      await start(segments: 4, moved: 4);
      forbidden([2]);
      await opened();
      final hold = rig.up.holds['/seg/2.m4s'] = Completer<void>();
      final l = layoutFor(rig, u);
      var got = 0;
      final done = Completer<void>();
      pumpFor(rig, u, 0, l.total - 1).stream.listen(
        (c) => got += c.length,
        onError: (Object _) {},
        onDone: done.complete,
      );
      await until(() => got >= l.slotStart(2), what: 'slots 0 and 1 sent');
      await until(() => rig.up.hits('/seg/2.m4s') == 1, what: 'the prefetch');
      await pumpEventQueue(times: 100);
      hold.complete();
      await done.future.timeout(const Duration(seconds: 10));
      expect(rig.up.hits('/seg/2.m4s'), 1);
      expect(rig.freshRuns, 1);
      expect(rig.w.failureOf(u), isNull);
    });

    test('and ends first: the demand asks again, one refresh', () async {
      await start(segments: 4, moved: 4);
      forbidden([2]);
      await opened();
      final store = p.segments!;
      store.prefetch(2);
      await until(
        () => rig.up.hits('/seg/2.m4s') == 1 && store.inFlight == 0,
        what: 'the prefetch to end',
      );
      expect(rig.freshRuns, 0, reason: 'a prefetch never refreshes');
      final r = await body(2, 3);
      expect(r.cut, isFalse);
      expect(r.bytes, expected(2, 3));
      expect(rig.up.hits('/seg/2.m4s'), 2);
      expect(rig.freshRuns, 1);
    });
  });

  test('two bodies on different slots share one refresh', () async {
    await start(segments: 4, moved: 4);
    forbidden([2, 3]);
    await opened();
    final results = await Future.wait([body(2, 2), body(3, 3)]);
    expect(results[0].bytes, expected(2, 2));
    expect(results[1].bytes, expected(3, 3));
    expect(results.any((r) => r.cut), isFalse);
    expect(rig.freshRuns, 1);
  });

  group('near the expiry', () {
    test('the refresh runs in the background, the swap comes later', () async {
      await start(expiry: true);
      await opened();
      expect((await body(0, 1)).cut, isFalse);
      expect(rig.freshRuns, 0, reason: 'far from the expiry: nothing starts');
      final hold = rig.up.holds['/g2/media.m3u8'] = Completer<void>();
      clock.advance(const Duration(minutes: 9));
      final r = await body(2, 2);
      expect(r.cut, isFalse);
      expect(r.bytes, expected(2, 2));
      expect(rig.freshRuns, 1);
      expect(p.answerGen, 1, reason: 'the reload is still held');
      expect(rig.up.hits('/seg/2.m4s'), 1, reason: 'served by the old links');
      hold.complete();
      await until(() => p.answerGen == 2, what: 'the swap');
      final after = await body(5, 5);
      expect(after.bytes, expected(5, 5));
      expect(rig.up.hits('/g2/seg/5.m4s'), 1);
      expect(rig.up.hits('/seg/5.m4s'), 0);
      expect(rig.w.failureOf(u), isNull);
    });

    for (final variant in ['the reload fails', 'the layout changed']) {
      test(
        '$variant: the song goes on over the old links, a later 403 still refreshes',
        () async {
          await start(
            dirs: const ['/g2', '/g3'],
            moved: variant == 'the reload fails' ? _segments : _segments - 1,
            expiry: true,
          );
          rig.serveGeneration('/g3', segments: _segments);
          if (variant == 'the reload fails') {
            rig.up.answer('/g2/media.m3u8', 404);
          }
          await opened();
          clock.advance(const Duration(minutes: 9));
          // Segment 5 is refused by its old link: a reactive refresh still
          // runs after the background one failed.
          forbidden([5]);
          final r = await body(2, 5);
          expect(r.cut, isFalse);
          expect(r.bytes, expected(2, 5));
          expect(rig.w.failureOf(u), isNull);
          expect(rig.freshRuns, 2);
          expect(rig.up.hits('/g3/seg/5.m4s'), 1);
          for (final k in [2, 3, 4]) {
            expect(rig.up.hits('/seg/$k.m4s'), 1, reason: 'old link of $k');
            expect(rig.up.hits('/g2/seg/$k.m4s'), 0);
          }
        },
      );
    }
  });

  test(
    'a 403 while a background reload is held: the urgent links win',
    () async {
      await start(dirs: const ['/g2', '/g3'], expiry: true);
      rig.serveGeneration('/g3', segments: _segments);
      await opened();
      rig.up.holds['/g2/media.m3u8'] = Completer<void>();
      final seg2 = rig.up.holds['/seg/2.m4s'] = Completer<void>();
      forbidden([2]);
      clock.advance(const Duration(minutes: 9));
      final running = body(2, 3);
      await reloadHeld('/g2/media.m3u8');
      seg2.complete();
      final r = await running;
      expect(r.cut, isFalse);
      expect(r.bytes, expected(2, 3));
      expect(rig.freshRuns, 2);
      expect(p.answerGen, 2);
      // The dropped reload finishes late and must not swap its links in.
      rig.up.holds['/g2/media.m3u8']!.complete();
      await until(
        () => rig.up.sockets.openSockets == 0,
        what: 'the dropped reload to close',
      );
      final after = await body(5, 5);
      expect(after.bytes, expected(5, 5));
      expect(rig.up.hits('/g3/seg/5.m4s'), 1);
      expect(rig.up.hits('/g2/seg/5.m4s') + rig.up.hits('/g2/init.mp4'), 0);
    },
  );

  group('the reload meets a failing playlist', () {
    test('a 503 once is ridden out: whole body, one fresh run', () async {
      await start();
      forbidden([2]);
      rig.up.failures['/g2/media.m3u8'] = [503];
      await opened();
      final r = await body(2, 3);
      expect(r.cut, isFalse);
      expect(r.bytes, expected(2, 3));
      expect(rig.freshRuns, 1);
      expect(rig.w.failureOf(u), isNull);
    });

    test('a 503 for ever is cut as http-503, not dead', () async {
      await start();
      forbidden([2]);
      rig.up.answer('/g2/media.m3u8', 503);
      await opened();
      final r = await body(2, 3);
      expect(r.cut, isTrue);
      expect(rig.w.failureOf(u)!.code, 'http-503');
      expect(p.dead, isNull);
      expect(rig.freshRuns, 1);
    });
  });

  test('another layout retires the stream; a new open serves it', () async {
    await start(moved: _segments - 1);
    forbidden([2]);
    await opened();
    final r = await body(2, 3);
    expect(r.cut, isTrue);
    final f = rig.w.failureOf(u)!;
    expect(f.kind, RemoteFailureKind.busy);
    expect(f.code, 'size-changed');
    expect(p.dead, isNotNull);
    expect((await rig.get(u, range: 'bytes=0-9')).status, 404);
    final again = await rig.opened();
    final fresh = rig.w.playthroughs.lookup(rig.w.key(again))!;
    expect(fresh, isNot(same(p)));
    expect(fresh.hls!.layout.segmentCount, _segments - 1);
  });

  test('fresh links refused as well: http-403, dead, one fresh run', () async {
    await start();
    forbidden([2]);
    rig.up.answer('/g2/media.m3u8', 403);
    await opened();
    final r = await body(2, 3);
    expect(r.cut, isTrue);
    expect(rig.w.failureOf(u)!.code, 'http-403');
    expect(p.dead, isNotNull);
    expect(rig.freshRuns, 1);
  });

  test(
    'a plugin update with a newly declared host: the song goes on',
    () async {
      await start(moved: _segments);
      // The fresh playlist puts its segments on a host the plugin declares only
      // after the update.
      rig.up.text(
        '/g2/media.m3u8',
        mediaText(segments: _segments, host: 'cdn.example.test/g2'),
      );
      forbidden([2]);
      Future<void> consent(List<String> hosts) =>
          (rig.w.db.update(
            rig.w.db.plugins,
          )..where((t) => t.installId.equals(rig.w.installId))).write(
            PluginsCompanion(consentedHostsJson: Value(jsonEncode(hosts))),
          );
      await consent(['stream.example.test']);
      await until(
        () => !rig.w.watcher
            .view(rig.w.installId)!
            .consentedHosts
            .contains('cdn.example.test'),
        what: 'the consent to narrow',
      );
      final gate = Completer<void>();
      rig.freshMoves(['/g2'], gate: () => gate.future);
      await opened();
      final running = body(2, 3);
      await until(() => rig.freshRuns == 1, what: 'the resolve to start');
      // The update lands while the plugin resolves.
      await consent(['stream.example.test', 'cdn.example.test']);
      await until(
        () => rig.w.watcher
            .view(rig.w.installId)!
            .consentedHosts
            .contains('cdn.example.test'),
        what: 'the update to arrive',
      );
      gate.complete();
      final r = await running;
      expect(r.cut, isFalse);
      expect(rig.w.failureOf(u), isNull);
    },
  );

  test('the playthrough ends during the reload: nothing recorded', () async {
    await start();
    forbidden([2]);
    await opened();
    rig.up.holds['/g2/media.m3u8'] = Completer<void>();
    final running = body(2, 3);
    await reloadHeld('/g2/media.m3u8');
    p.end();
    await running;
    rig.up.holds['/g2/media.m3u8']!.complete();
    expect(rig.w.failureOf(u), isNull);
    expect(rig.w.cuts, isEmpty);
    expect(await rig.up.settledSockets(), 0);
    expect(rig.up.hits('/g2/init.mp4'), 0);
  });
}
