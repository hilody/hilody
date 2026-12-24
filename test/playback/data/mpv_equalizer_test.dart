import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/data/media_kit_engine.dart';
import 'package:hilody/src/playback/data/mpv_equalizer.dart';
import 'package:hilody/src/playback/data/silent_audio_engine.dart';
import 'package:hilody/src/playback/domain/equalizer.dart';

import '../support/fake_mpv_console.dart';

/// A console that stores `af`, and can fail or hold its set.
class _Mpv extends FakeMpvConsole {
  _Mpv() : super(accepted: {'af'});

  bool failing = false;
  int tries = 0;

  /// When set, a set of `af` waits for it.
  Future<void>? gate;

  List<String> get afs => [
    for (final s in sets)
      if (s.$1 == 'af') s.$2,
  ];

  @override
  Future<void> set(String name, String value) async {
    if (name == 'af') {
      tries++;
      await gate;
      if (failing) throw StateError('set refused');
    }
    await super.set(name, value);
  }
}

EqualizerState _eq(double db) => EqualizerState(enabled: true, gains: [db]);

const _step = Duration(milliseconds: 10);

void main() {
  late _Mpv mpv;
  late MediaKitEngine engine;

  // testWidgets gives the fake clock; the engine is made inside its zone.
  Future<void> run(WidgetTester tester, Future<void> Function() body) async {
    mpv = _Mpv();
    engine = MediaKitEngine(mpv: mpv);
    await body();
    unawaited(engine.dispose());
    await tester.pump(const Duration(seconds: 6));
  }

  testWidgets('a fresh mpv needs nothing for an equalizer that is off', (
    tester,
  ) async {
    await run(tester, () async {
      unawaited(engine.setEqualizer(EqualizerState()));
      await tester.pump(_step);
      expect(mpv.tries, 0);
    });
  });

  testWidgets('a drag sends the first value, then only the newest, 150 ms '
      'apart', (tester) async {
    await run(tester, () async {
      unawaited(engine.setEqualizer(_eq(1)));
      await tester.pump(_step);
      expect(mpv.afs, [_eq(1).mpvFilter]);

      var done = false;
      for (final db in [2.0, 3.0, 4.0]) {
        unawaited(engine.setEqualizer(_eq(db)).then((_) => done = true));
        await tester.pump(_step);
      }
      // 40 ms after the first send.
      expect(mpv.afs, hasLength(1));
      await tester.pump(const Duration(milliseconds: 90));
      expect(mpv.afs, hasLength(1));
      expect(done, isFalse);
      await tester.pump(const Duration(milliseconds: 30));
      expect(mpv.afs, [_eq(1).mpvFilter, _eq(4).mpvFilter]);
      expect(done, isTrue);
    });
  });

  testWidgets('the same value is not sent again', (tester) async {
    await run(tester, () async {
      unawaited(engine.setEqualizer(_eq(3)));
      await tester.pump(const Duration(seconds: 1));
      unawaited(engine.setEqualizer(_eq(3)));
      await tester.pump(const Duration(seconds: 1));
      expect(mpv.tries, 1);
    });
  });

  testWidgets('a value set while another is in flight still arrives', (
    tester,
  ) async {
    await run(tester, () async {
      final gate = Completer<void>();
      mpv.gate = gate.future;
      unawaited(engine.setEqualizer(_eq(1)));
      await tester.pump(_step);
      unawaited(engine.setEqualizer(_eq(2)));
      mpv.gate = null;
      gate.complete();
      await tester.pump(const Duration(seconds: 1));
      expect(mpv.props['af'], _eq(2).mpvFilter);
    });
  });

  testWidgets('a failed set is not thrown and is sent again next time', (
    tester,
  ) async {
    await run(tester, () async {
      mpv.failing = true;
      unawaited(engine.setEqualizer(_eq(3)));
      await tester.pump(const Duration(seconds: 1));
      expect(mpv.tries, 1);
      mpv.failing = false;
      unawaited(engine.setEqualizer(_eq(3)));
      await tester.pump(const Duration(seconds: 1));
      expect(mpv.props['af'], _eq(3).mpvFilter);
    });
  });

  testWidgets('nothing is sent before mpv is ready, then only the newest', (
    tester,
  ) async {
    final mpv = _Mpv();
    final ready = Completer<void>();
    final equalizer = MpvEqualizer(
      console: mpv,
      ready: () => ready.future,
      isDisposed: () => false,
    );
    unawaited(equalizer.apply(_eq(1)));
    await tester.pump(const Duration(seconds: 1));
    unawaited(equalizer.apply(_eq(2)));
    await tester.pump(const Duration(seconds: 1));
    expect(mpv.tries, 0);
    ready.complete();
    await tester.pump(_step);
    expect(mpv.afs, [_eq(2).mpvFilter]);
    equalizer.dispose();
  });

  testWidgets('a value that came during a failing set is sent, 150 ms later', (
    tester,
  ) async {
    await run(tester, () async {
      final gate = Completer<void>();
      mpv
        ..gate = gate.future
        ..failing = true;
      unawaited(engine.setEqualizer(_eq(1)));
      await tester.pump(_step);
      unawaited(engine.setEqualizer(_eq(2)));
      gate.complete();
      await tester.pump(_step);
      mpv
        ..gate = null
        ..failing = false;
      await tester.pump(const Duration(milliseconds: 120));
      expect(mpv.tries, 1);
      await tester.pump(const Duration(milliseconds: 40));
      expect(mpv.afs, [_eq(2).mpvFilter]);
    });
  });

  testWidgets('dispose while a value waits sends nothing more and leaves no '
      'timer', (tester) async {
    mpv = _Mpv();
    engine = MediaKitEngine(mpv: mpv);
    unawaited(engine.setEqualizer(_eq(1)));
    await tester.pump(_step);
    var done = false;
    unawaited(engine.setEqualizer(_eq(2)).then((_) => done = true));
    await tester.pump(_step);
    await engine.dispose();
    await tester.pump();
    expect(done, isTrue);
    expect(mpv.tries, 1);
    await engine.setEqualizer(_eq(3));
    expect(mpv.tries, 1);
    // testWidgets itself fails on a pending timer.
  });

  test('the silent engine keeps the last state', () async {
    final silent = SilentAudioEngine();
    await silent.setEqualizer(_eq(3));
    expect(silent.equalizer, _eq(3));
    await silent.dispose();
  });
}
