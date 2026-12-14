import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/platform/domain/setting.dart';
import 'package:logging/logging.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/domain/playback_loading.dart';
import 'package:kanaru/src/playback/domain/playback_settings.dart';
import 'package:kanaru/src/playback/domain/playback_notice.dart';
import 'package:kanaru/src/playback/domain/playback_views.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/playback/domain/repeat_mode.dart';

import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

const _tick = Duration(milliseconds: 25);
const _sleepTick = Duration(milliseconds: 50);
const _length = Duration(minutes: 3);

void main() {
  late Harness h;
  tearDown(() => h.close());

  Future<void> make({int outMs = 0, int inMs = 0}) async {
    h = await Harness.create();
    await h.settings.write(fadeOutMsSetting.key, outMs);
    await h.settings.write(fadeInMsSetting.key, inMs);
  }

  /// Plays from the first entry and reports the file open.
  Future<void> open() async {
    await h.play();
    await h.settle();
    h.engine.emit(EngineLoaded(h.loadedToken, _length));
    await h.settle();
  }

  double stored() => readSetting(h.settings, speedSetting);

  Future<void> ramp(int ms) async {
    await h.settle();
    h.stallMs += ms;
    h.ticker.fireFor(_tick);
    await h.settle();
  }

  List<String> volumes() =>
      h.engine.commands.where((c) => c.startsWith('volume:')).toList();

  group('setSpeed', () {
    setUp(() async => make());

    test('is snapped to the grid, clamped, and saved', () async {
      await open();
      await h.c.setSpeed(1.27);
      expect(stored(), 1.25);
      await h.c.setSpeed(7);
      expect(stored(), 2);
      await h.c.setSpeed(0.1);
      expect(stored(), 0.5);
      await h.c.setSpeed(double.nan);
      expect(stored(), 1);
      await h.c.setSpeed(double.infinity);
      expect(stored(), 1);
      expect(h.engine.speeds, [1, 1.25, 2, 0.5, 1, 1]);
    });

    test('1.1 stays 1.1 and the engine gets exactly that', () async {
      await open();
      await h.c.setSpeed(1.1);
      expect(stored(), 1.1);
      expect(h.engine.speeds.last, 1.1);
      await h.c.changeSpeedBy(1);
      await h.c.changeSpeedBy(-1);
      expect(h.engine.speeds.last, 1.1);
      expect(stored(), 1.1);
    });

    test('the transport view carries it', () async {
      final seen = <TransportView>[];
      h.c.transport.listen(seen.add);
      await open();
      await h.c.setSpeed(1.5);
      await h.settle();
      expect(seen.last.speed, 1.5);
      expect(seen.first.speed, 1);
    });

    test(
      'a change reconciles nothing and sends no other engine call',
      () async {
        await open();
        h.engine.commands.clear();
        await h.c.setSpeed(2);
        await h.c.changeSpeedBy(-3);
        await h.settle();
        expect(h.engine.commands, isEmpty);
      },
    );

    test(
      'a change does not retry a pause that failed (no reconcile)',
      () async {
        await open();
        h.engine.pauseError = StateError('gone');
        await h.c.pause();
        await h.settle();
        h.engine.pauseError = null;
        h.engine.commands.clear();
        await h.c.setSpeed(1.5);
        await h.c.changeSpeedBy(1);
        await h.settle();
        expect(h.engine.commands, isEmpty);
        // Another command does reconcile: the retry happens there.
        await h.c.setRepeat(RepeatMode.all);
        await h.settle();
        expect(h.engine.commands, contains('pause'));
      },
    );

    test('before the engine exists nothing is sent', () async {
      await h.c.setSpeed(1.5);
      expect(h.engineCreations, 0);
      expect(h.engine.speeds, isEmpty);
      expect(stored(), 1.5);
    });

    test('an engine failure is logged, the speed stays', () async {
      await open();
      h.engine.speedFailures = 1;
      await h.c.setSpeed(1.5);
      expect(stored(), 1.5);
      await h.c.changeSpeedBy(1);
      expect(h.engine.speeds.last, 1.55);
    });
  });

  group('the first send fails', () {
    setUp(() async => make());

    test('the song still plays and the failure is logged', () async {
      final logs = <LogRecord>[];
      Logger.root.level = Level.ALL;
      final sub = Logger.root.onRecord.listen(logs.add);
      addTearDown(sub.cancel);
      await h.c.setSpeed(1.5);
      h.engine.speedFailures = 1;
      await open();
      expect(h.engine.speeds, [1.5]);
      expect(h.engine.commands, contains('load'));
      expect(h.c.queueState.current, 0);
      expect(
        logs.where((r) => r.message.contains('speed failed')),
        hasLength(1),
      );
      // A later change still goes through.
      await h.c.changeSpeedBy(1);
      expect(h.engine.speeds.last, 1.55);
    });
  });

  group('changeSpeedBy', () {
    setUp(() async => make());

    test('whole steps of 0.05, kept in range', () async {
      await open();
      await h.c.changeSpeedBy(5);
      expect(stored(), 1.25);
      await h.c.changeSpeedBy(-100);
      expect(stored(), 0.5);
      await h.c.changeSpeedBy(100);
      expect(stored(), 2);
    });

    test('held keys lose no step', () async {
      await open();
      final pending = [for (var i = 0; i < 7; i++) h.c.changeSpeedBy(1)];
      await Future.wait(pending);
      expect(stored(), 1.35);
      // The first call is the engine's own start at 1×.
      expect(h.engine.speeds, [1, 1.05, 1.1, 1.15, 1.2, 1.25, 1.3, 1.35]);
    });

    test(
      'a step after a held engine call still counts from the last',
      () async {
        await open();
        final gate = Completer<void>();
        h.engine.speedGate = gate.future;
        final a = h.c.changeSpeedBy(1);
        final b = h.c.changeSpeedBy(1);
        gate.complete();
        await Future.wait([a, b]);
        expect(stored(), 1.1);
      },
    );
  });

  group('the engine and the first sound', () {
    test('a saved speed reaches the engine before the first load', () async {
      await make();
      await h.settings.write(speedSetting.key, 1.25);
      await h.restart();
      await open();
      expect(h.engine.speeds, [1.25]);
      expect(h.engine.speedAtLoad, [1.25]);
    });

    test('a stored number off the grid is snapped on read', () async {
      await make();
      await h.settings.write(speedSetting.key, 1.27);
      await h.restart();
      await open();
      expect(h.engine.speedAtLoad, [1.25]);
    });

    test('a speed set before the first play is in place at its load', () async {
      await make();
      await h.c.setSpeed(0.75);
      await open();
      expect(h.engine.speedAtLoad.first, 0.75);
    });

    test('without a saved speed the engine starts at 1', () async {
      await make();
      await open();
      expect(h.engine.speedAtLoad, [1]);
    });

    test('a load never changes it', () async {
      await make();
      await open();
      await h.c.setSpeed(1.5);
      await h.c.next();
      await h.settle();
      await h.c.stop();
      await h.c.play();
      await h.settle();
      expect(h.engine.speeds, [1, 1.5]);
      expect(stored(), 1.5);
    });
  });

  group('what a speed change must not touch', () {
    test('no loading ring across a change', () async {
      await make();
      await open();
      final seen = <PlaybackLoading>[];
      h.c.loading.listen(seen.add);
      await h.c.setSpeed(2);
      await h.c.changeSpeedBy(-4);
      await h.settle();
      h.loadingTicker.fireFor(const Duration(milliseconds: 500));
      await h.settle();
      expect(h.c.loadingNow.kind, LoadingKind.none);
      expect(seen.where((l) => l.kind != LoadingKind.none), isEmpty);
    });

    test('a running sleep fade goes on', () async {
      await make();
      await open();
      h.engine.tickPosition(const Duration(seconds: 10));
      await h.settle();
      await h.c.fadeOutForSleep(const Duration(seconds: 10));
      h.now += 5000;
      h.ticker.fireFor(_sleepTick);
      await h.settle();
      expect(volumes().last, 'volume:50');
      await h.c.setSpeed(1.5);
      expect(volumes().last, 'volume:50', reason: 'no restore of the level');
      h.now += 2500;
      h.ticker.fireFor(_sleepTick);
      await h.settle();
      expect(volumes().last, 'volume:25');
    });

    test('a running pause fade goes on to its pause', () async {
      await make(outMs: 1000);
      await open();
      h.engine.tickPosition(const Duration(seconds: 10));
      await h.settle();
      h.engine.commands.clear();
      await h.c.pause();
      await ramp(500);
      expect(volumes(), ['volume:50']);
      await h.c.setSpeed(1.5);
      expect(volumes(), ['volume:50']);
      await ramp(500);
      expect(h.engine.commands.contains('pause'), isTrue);
      expect(h.engine.commands.last, 'volume:100');
    });

    test('a running play fade goes on to full level', () async {
      await make(inMs: 1000);
      await open();
      h.engine.tickPosition(const Duration(seconds: 10));
      await h.settle();
      await h.c.pause();
      await h.settle();
      h.engine.commands.clear();
      await h.c.play();
      await h.settle();
      await ramp(500);
      final before = volumes();
      await h.c.setSpeed(1.5);
      expect(volumes(), before);
      await ramp(500);
      expect(volumes().last, 'volume:100');
    });
  });

  group('the pause fade near the end counts the clock', () {
    /// Open, [left] of the song to go, a 1 s fade-out set, Pause pressed.
    Future<void> nearEnd(double speed, Duration left) async {
      await make(outMs: 1000);
      await h.c.setSpeed(speed);
      await open();
      h.engine.tickPosition(_length - left);
      await h.settle();
      h.engine.commands.clear();
      await h.c.pause();
      await h.settle();
    }

    // The ramp may last at most (song left / speed) - 1000 ms of clock time.
    test('an own 2x speed leaves no fade with 2040 ms of song left', () async {
      await make(outMs: 1000);
      await open();
      await h.c.setSongSpeed(h.tracks.first, on: true);
      await h.c.setSpeed(2);
      h.engine.tickPosition(_length - const Duration(milliseconds: 2040));
      await h.settle();
      h.engine.commands.clear();
      await h.c.pause();
      await h.settle();
      expect(stored(), 1);
      expect(h.engine.commands, ['pause']);
    });

    test('1x: 1400 ms of song leave 400 ms', () async {
      await nearEnd(1, const Duration(milliseconds: 1400));
      await ramp(200);
      expect(volumes(), ['volume:50']);
      await ramp(200);
      expect(h.engine.commands.last, 'volume:100');
      expect(h.engine.commands.contains('pause'), isTrue);
    });

    test('2x: 2700 ms of song are 1350 ms of clock, 350 ms of ramp', () async {
      await nearEnd(2, const Duration(milliseconds: 2700));
      await ramp(175);
      expect(volumes(), ['volume:50']);
      expect(h.engine.commands.contains('pause'), isFalse);
      await ramp(175);
      expect(h.engine.commands.last, 'volume:100');
      expect(h.engine.commands.contains('pause'), isTrue);
    });

    test('0.5x: 700 ms of song are 1400 ms of clock, 400 ms of ramp', () async {
      await nearEnd(0.5, const Duration(milliseconds: 700));
      await ramp(200);
      expect(volumes(), ['volume:50']);
      expect(h.engine.commands.contains('pause'), isFalse);
      await ramp(200);
      expect(h.engine.commands.last, 'volume:100');
      expect(h.engine.commands.contains('pause'), isTrue);
    });

    test('2x: 2040 ms of song leave 20 ms: a plain pause', () async {
      await nearEnd(2, const Duration(milliseconds: 2040));
      expect(h.engine.commands, ['pause']);
    });

    test('0.5x: 550 ms of song are 1100 ms: a ramp of 100 ms', () async {
      await nearEnd(0.5, const Duration(milliseconds: 550));
      expect(h.engine.commands.contains('pause'), isFalse);
      expect(h.ticker.active, 1);
    });

    test('1x: the same 550 ms of song is a plain pause', () async {
      await nearEnd(1, const Duration(milliseconds: 550));
      expect(h.engine.commands, ['pause']);
    });

    test('a fade far from the end keeps its full length at 2x', () async {
      await nearEnd(2, const Duration(seconds: 20));
      await ramp(500);
      expect(volumes(), ['volume:50']);
    });
  });

  group('listens count song time', () {
    Future<List<int>> listened() async => [
      for (final r
          in await h.db.customSelect('SELECT listened_ms FROM play_log').get())
        r.read<int>('listened_ms'),
    ];

    /// One tick every 4 clock seconds at [speed] (8 s of song at 2×, beyond
    /// the seek slack): the position moves [speed] s per clock second.
    Future<void> hear(
      double speed, {
      required int from,
      required int to,
    }) async {
      var pos = from.toDouble();
      while (pos < to) {
        h.mono += const Duration(seconds: 4);
        pos += speed * 4;
        h.engine.tickPosition(Duration(milliseconds: (pos * 1000).round()));
        await h.settle();
      }
    }

    for (final speed in [0.5, 1.0, 2.0]) {
      test('a song heard to 60 % counts at $speed×', () async {
        await make();
        await h.c.setSpeed(speed);
        await open();
        h.engine.tickPosition(Duration.zero);
        await hear(speed, from: 0, to: 108);
        await h.c.stop();
        await h.settle();
        await h.c.flushListens();
        final rows = await listened();
        expect(rows, hasLength(1));
        expect(rows.single, inInclusiveRange(100000, 116000));
      });
    }

    test(
      'an own speed counts song time independently of the setting',
      () async {
        await make();
        await open();
        await h.c.setSongSpeed(h.tracks.first, on: true);
        await h.c.setSpeed(2);
        expect(stored(), 1);
        h.engine.tickPosition(Duration.zero);
        await hear(2, from: 0, to: 108);
        await h.c.stop();
        await h.settle();
        await h.c.flushListens();
        expect((await listened()).single, inInclusiveRange(100000, 116000));
      },
    );

    test('a change in the middle adds and loses nothing', () async {
      await make();
      await open();
      h.engine.tickPosition(Duration.zero);
      await hear(1, from: 0, to: 40);
      await h.c.setSpeed(2);
      await hear(2, from: 40, to: 108);
      await h.c.stop();
      await h.settle();
      await h.c.flushListens();
      final rows = await listened();
      expect(rows, hasLength(1));
      expect(rows.single, inInclusiveRange(100000, 120000));
    });
  });

  group('the guards compare song positions, so 2x changes none', () {
    Duration sec(int n) => Duration(seconds: n);

    test('seek guard: a stale tick is dropped, a tick 0.9 s of song past '
        'the target lands', () async {
      await make();
      await h.c.setSpeed(2);
      await open();
      h.engine.tickPosition(sec(10));
      await h.settle();
      final gate = Completer<void>();
      h.engine.seekGate = gate.future;
      final seek = h.c.seek(sec(120));
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      h.engine.tickPosition(sec(12)); // the old song time, in flight
      for (var i = 0; i < 5; i++) {
        await Future<void>.delayed(Duration.zero);
      }
      gate.complete();
      await seek;
      await h.settle();
      h.engine.tickPosition(sec(14));
      await h.settle();
      expect(readSetting(h.settings, positionMsSetting), 120000);
      h.engine.tickPosition(const Duration(milliseconds: 120900));
      await h.settle();
      h.engine.tickPosition(const Duration(milliseconds: 123100));
      await h.settle();
      final p = await h.c.position.first;
      expect(p.position, const Duration(milliseconds: 123100));
    });

    Future<FakeRemotePlayback> remote() async {
      final port = FakeRemotePlayback();
      await h.close();
      h = await Harness.create(tracks: 0, remoteTracks: 3, remote: port);
      return port;
    }

    Future<EngineToken> playAt(Duration at, Duration length) async {
      await h.play();
      await h.settle();
      final token = h.loadedToken;
      h.engine.emit(EngineLoaded(token, length));
      await h.settle();
      h.engine.tickPosition(at);
      await h.settle();
      return token;
    }

    test('stall check: ticks that move 2 s per second keep it quiet, a '
        'standstill still asks after 5 s', () async {
      await make();
      final port = await remote();
      await h.c.setSpeed(2);
      await playAt(sec(60), sec(200));
      for (var i = 1; i <= 20; i++) {
        h.engine.tickPosition(sec(60 + 2 * i));
        await h.advanceStall(sec(1));
      }
      expect(port.failureCalls, 0);
      await h.advanceStall(sec(4));
      expect(port.failureCalls, 0);
      await h.advanceStall(sec(1));
      expect(port.failureCalls, 1);
    });

    test('cut check: an end within the margin of a 3 minute song is '
        'natural at 2x too, an early one is a cut', () async {
      await make();
      final port = await remote();
      await h.c.setSpeed(2);
      port.failures[h.remoteUri(0)] = RemoteFailure(
        RemoteFailureKind.track,
        installId: 'inst-1',
        sourceName: 'Zing',
      );
      final first = await playAt(sec(176), const Duration(minutes: 3));
      h.engine.emit(EngineEnded(first));
      await h.settle();
      await h.settle();
      expect(h.notices.whereType<TrackFailed>(), isEmpty);
    });

    test('cut check: an end at 60 s of a 200 s song is a cut at 2x', () async {
      await make();
      final port = await remote();
      await h.c.setSpeed(2);
      port.failures[h.remoteUri(0)] = RemoteFailure(
        RemoteFailureKind.track,
        installId: 'inst-1',
        sourceName: 'Zing',
      );
      final first = await playAt(sec(60), sec(200));
      h.engine.emit(EngineEnded(first));
      await h.settle();
      await h.settle();
      expect(h.notices.whereType<TrackFailed>(), hasLength(1));
    });
  });
}
