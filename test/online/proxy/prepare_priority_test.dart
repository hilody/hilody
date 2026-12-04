import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/online/data/proxy/playthroughs.dart';
import 'package:kanaru/src/online/data/proxy/prepare_flow.dart';
import 'package:kanaru/src/plugins/domain/run/run_outcome.dart';

import '../../playback/support/manual_open_clock.dart';
import '../../support/async_settle.dart';
import 'support/prepare_support.dart';
import 'support/pump_harness.dart';
import 'support/proxy_world.dart';
import 'support/sniff_bytes.dart';

void main() {
  group('the playing track comes before a prepare', () {
    final pr = PumpHarness();
    tearDown(pr.close);

    test(
      'a 403 mid-body ends a prepare still opening, then refreshes',
      () async {
        await pr.start(
          data: mp3Stream(20000),
          limits: manualLimits,
          clock: ManualOpenClock(),
        );
        pr.w.scriptStream(url: '$streamUrl?sig=1');
        final u = await pr.opened();
        pr.w.fixture.forbidUnless((r) => r.query, {'sig=2'});
        // The next track's prepare never answers by itself.
        final gate = Completer<RunOutcome>();
        var held = false;
        pr.w.runner.on(pr.w.installId, 'stream', (req, _) {
          if (itemOf(req) == 'c' && !held) {
            held = true;
            return gate.future;
          }
          return RunOk(
            jsonEncode({'url': '$streamUrl?sig=2', 'mimeType': 'audio/mpeg'}),
          );
        });
        final c = pr.w.url(item: 'c');
        await pr.w.prepare(c);
        await until(() => pr.w.runsOf('c').length == 1);

        final got = await pr.drain(pr.pumpOf(u));

        expect(got.cut, isFalse);
        expect(pr.w.runner.cancelled.map(itemOf), ['c']);
        expect(pr.w.playthroughs.lookup(pr.w.key(c)), isNull);
        expect(pr.w.runsOf('song-1').last.urgent, isTrue);
        expect(pr.w.failureOf(c), isNull);
      },
    );
  });

  group('prepare cap', () {
    late ProxyWorld w;

    setUp(() async => w = await ProxyWorld.start());
    tearDown(() => w.close());

    test('a capped prepare keeps the warm one', () async {
      final c = w.url(item: 'c');
      await w.prepare(c);
      await until(() => w.playthroughs.lookup(w.key(c))!.opened.isCompleted);
      final warm = w.playthroughs.lookup(w.key(c))!;
      w.hold({'d', 'e'});
      final opening = [w.open(w.url(item: 'd')), w.open(w.url(item: 'e'))];
      await until(() => w.playthroughs.resolving(w.installId) == 2);

      await PrepareFlow(w.playthroughs).run(w.url(item: 'f'));

      expect(w.playthroughs.lookup(w.key(w.url(item: 'f'))), isNull);
      expect(warm.ended, isFalse);
      expect(w.playthroughs.lookup(w.key(c)), same(warm));
      w.playthroughs.close();
      await Future.wait(opening);
    });
  });
}
