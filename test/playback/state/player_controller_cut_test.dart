import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/domain/play_intent.dart';
import 'package:kanaru/src/playback/domain/playback_notice.dart';
import 'package:kanaru/src/playback/domain/remote_playback.dart';
import 'package:kanaru/src/playback/domain/queue_logic.dart';
import 'package:kanaru/src/playback/domain/sleep_stop_policy.dart';
import 'package:kanaru/src/playback/domain/playback_settings.dart';

import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

RemoteFailure _failure(
  RemoteFailureKind kind, {
  String? code,
  RemoteFailureCause? cause,
  DateTime? until,
  Duration? pauseLength,
}) => RemoteFailure(
  kind,
  installId: 'inst-1',
  sourceName: 'Zing',
  code: code,
  cause: cause,
  until: until,
  pauseLength: pauseLength,
);

/// A policy that counts the natural ends it is told about.
class _Policy implements SleepStopPolicy {
  int ended = 0;

  @override
  bool stopsAfterCurrent(QueueState queue, int repeatTimes) => false;

  @override
  void trackEnded() => ended++;
}

Duration _s(int n) => Duration(seconds: n);

void main() {
  late FakeRemotePlayback port;
  late Harness h;
  late List<TrackEnd> ends;

  Future<void> make({
    int remote = 4,
    int locals = 0,
    int durationMs = 200000,
  }) async {
    port = FakeRemotePlayback();
    h = await Harness.create(
      tracks: locals,
      remoteTracks: remote,
      remote: port,
      remoteDurationMs: durationMs,
    );
    addTearDown(h.close);
    ends = [];
    h.c.trackEnds.listen(ends.add);
  }

  Future<void> settle() async {
    await h.settle();
    await h.settle();
  }

  /// Plays from the first entry, opened and at [at].
  Future<EngineToken> playAt(Duration at, {Duration? length}) async {
    await h.play();
    await settle();
    final token = h.loadedToken;
    h.engine.emit(EngineLoaded(token, length ?? const Duration(seconds: 200)));
    await settle();
    h.engine.tickPosition(at);
    await settle();
    return token;
  }

  EngineToken handed() => h.engine.nexts.last!.token;

  group('track class cut', () {
    test('advance keeps the engine move: failed notice, no end', () async {
      await make();
      final policy = _Policy();
      await h.c.setSleepStopPolicy(policy);
      port.failures[h.remoteUri(0)] = _failure(
        RemoteFailureKind.track,
        code: 'http-403',
        cause: RemoteFailureCause.gone,
      );
      await playAt(_s(60));
      final next = handed();

      h.engine.emit(EngineAdvanced(next));
      await settle();

      expect(h.engine.loads, hasLength(1), reason: 'mpv keeps playing it');
      expect(h.c.queueState.current, 1);
      expect(h.c.intent, PlayIntent.playing);
      final failed = h.notices.whereType<TrackFailed>().single;
      expect(failed.title, 'Shape of You');
      expect(failed.code, 'http-403');
      expect(ends, isEmpty);
      expect(policy.ended, 0);
    });

    test('advance back to the same entry jumps instead', () async {
      await make(remote: 3);
      await h.c.setRepeat(RepeatMode.one);
      port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
      await playAt(_s(60));

      h.engine.emit(EngineAdvanced(handed()));
      await settle();

      expect(h.notices.whereType<TrackFailed>(), hasLength(1));
      expect(h.c.queueState.current, 1);
      expect(h.engine.loads, hasLength(2));
      expect(ends, isEmpty);
    });

    test('end: failed notice, next entry loads, no end event', () async {
      await make();
      final policy = _Policy();
      await h.c.setSleepStopPolicy(policy);
      port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
      final first = await playAt(_s(60));

      h.engine.emit(EngineEnded(first));
      await settle();

      expect(h.notices.whereType<TrackFailed>(), hasLength(1));
      expect(h.c.queueState.current, 1);
      expect(h.engine.loads, hasLength(2));
      expect(ends, isEmpty);
      expect(policy.ended, 0);
    });

    test('a late second end of the cut entry is ignored', () async {
      await make();
      port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
      final first = await playAt(_s(60));

      h.engine.emit(EngineEnded(first));
      h.engine.emit(EngineEnded(first));
      await settle();

      expect(h.notices.whereType<TrackFailed>(), hasLength(1));
      expect(h.c.queueState.current, 1);
      expect(h.engine.loads, hasLength(2));
    });

    test('idle with a handed next: the current is checked first', () async {
      await make();
      port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
      await playAt(_s(60));

      h.engine.emit(EngineFailed(handed(), 'open failed'));
      await settle();

      final failed = h.notices.whereType<TrackFailed>().single;
      expect(failed.title, 'Shape of You');
      expect(h.c.queueState.current, 1, reason: 'the next is not marked bad');
      expect(h.engine.loads, hasLength(2));
    });

    test('removed plugin: re-resolve, grouped skip', () async {
      await make(remote: 2, locals: 1);
      port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.sourceRemoved);
      final first = await playAt(_s(60));
      port.removed.add('inst-1');

      h.engine.emit(EngineEnded(first));
      await settle();

      expect(h.notices.whereType<TrackSkipped>(), hasLength(1));
      expect(h.notices.whereType<TrackFailed>(), isEmpty);
      expect(ends, isEmpty);
    });

    test(
      'three cuts of one install in a row pause; a natural end resets',
      () async {
        await make(remote: 6);
        for (final i in [0, 1, 3, 4]) {
          port.failures[h.remoteUri(i)] = _failure(RemoteFailureKind.track);
        }
        await h.play();
        await settle();
        Future<void> endCurrent(Duration at) async {
          final t = h.loadedToken;
          h.engine.emit(EngineLoaded(t, const Duration(seconds: 200)));
          await settle();
          h.engine.tickPosition(at);
          await settle();
          h.engine.emit(EngineEnded(t));
          await settle();
        }

        // R0 cut, R1 cut, R2 natural, R3 cut, R4 cut: never three in a row.
        await endCurrent(_s(60));
        await endCurrent(_s(60));
        await endCurrent(_s(199));
        await endCurrent(_s(60));
        await endCurrent(_s(60));
        expect(h.notices.whereType<PausedSourceBusy>(), isEmpty);
        expect(h.notices.whereType<TrackFailed>(), hasLength(4));
        expect(ends, hasLength(1));
      },
    );

    test('the third cut in a row pauses with a busy notice', () async {
      await make(remote: 6);
      port.fallback = _failure(RemoteFailureKind.track);
      await h.play();
      await settle();
      for (var i = 0; i < 3; i++) {
        final t = h.loadedToken;
        h.engine.emit(EngineLoaded(t, const Duration(seconds: 200)));
        await settle();
        h.engine.tickPosition(_s(30));
        await settle();
        h.engine.emit(EngineEnded(t));
        await settle();
      }
      expect(h.notices.whereType<TrackFailed>(), hasLength(2));
      expect(h.notices.last, isA<PausedSourceBusy>());
      expect(h.c.intent, PlayIntent.paused);
      expect(h.c.queueState.current, 2);
    });
  });

  group('source and network cut', () {
    for (final (kind, matcher) in [
      (RemoteFailureKind.offline, isA<PausedOffline>()),
      (RemoteFailureKind.busy, isA<PausedSourceBusy>()),
      (RemoteFailureKind.needsConfig, isA<PausedNeedsConfig>()),
    ]) {
      test(
        '$kind pauses at the furthest position; retry reopens there',
        () async {
          await make();
          port.failures[h.remoteUri(0)] = _failure(kind);
          final first = await playAt(_s(60));
          // A tick of the next file leaks in before the end is handled.
          h.engine.tickPosition(const Duration(milliseconds: 200));
          h.engine.emit(EngineEnded(first));
          await settle();

          expect(h.notices.single, matcher);
          expect(h.c.intent, PlayIntent.paused);
          expect(h.c.queueState.current, 0);
          expect(h.settings.read(positionMsSetting.key), 60000);
          expect(ends, isEmpty);
          expect(h.engine.loads, hasLength(1));

          await h.c.play();
          await settle();
          if (kind == RemoteFailureKind.needsConfig) return;
          expect(h.engine.loads, hasLength(2));
          expect(h.engine.lastStart, _s(60));
        },
      );
    }

    test('rate limited pauses with its length', () async {
      await make();
      port.failures[h.remoteUri(0)] = _failure(
        RemoteFailureKind.rateLimited,
        until: DateTime.fromMillisecondsSinceEpoch(h.now + 600000),
        pauseLength: const Duration(minutes: 10),
      );
      final first = await playAt(_s(30));
      h.engine.emit(EngineEnded(first));
      await settle();
      expect(h.notices.single, isA<PausedRateLimited>());
      expect(h.settings.read(positionMsSetting.key), 30000);
    });

    test('advance cut by the network pauses on the cut entry', () async {
      await make();
      port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.offline);
      await playAt(_s(45));

      h.engine.emit(EngineAdvanced(handed()));
      await settle();

      expect(h.notices.single, isA<PausedOffline>());
      expect(h.c.queueState.current, 0);
      expect(h.settings.read(positionMsSetting.key), 45000);
    });
  });

  group('natural end', () {
    test('a record near the end of a 3 minute track is not a cut', () async {
      await make(durationMs: 180000);
      port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
      final first = await playAt(_s(176), length: const Duration(minutes: 3));
      h.engine.emit(EngineEnded(first));
      await settle();
      expect(h.notices.whereType<TrackFailed>(), isEmpty);
      expect(ends, hasLength(1));
    });

    test('the margin is 1 % on a 20 minute track', () async {
      await make(durationMs: 1200000);
      port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
      final first = await playAt(_s(1189), length: const Duration(minutes: 20));
      h.engine.emit(EngineEnded(first));
      await settle();
      expect(h.notices.whereType<TrackFailed>(), isEmpty);
      expect(ends, hasLength(1));
    });

    test('no record: natural end', () async {
      await make();
      final first = await playAt(_s(60));
      h.engine.emit(EngineEnded(first));
      await settle();
      expect(h.notices, isEmpty);
      expect(ends, hasLength(1));
      expect(h.c.queueState.current, 1);
    });

    test('a port that never answers: natural after the wait', () async {
      await make();
      port.failureNever = true;
      final first = await playAt(_s(60));
      h.engine.emit(EngineEnded(first));
      await pumpEventQueue();
      expect(ends, isEmpty, reason: 'still waiting for the port');
      h.failureTicker.fire();
      await settle();
      expect(ends, hasLength(1));
      expect(h.notices, isEmpty);
    });

    test('a local entry never asks the port', () async {
      await make(remote: 0, locals: 3);
      final first = await playAt(_s(60));
      h.engine.emit(EngineEnded(first));
      await settle();
      expect(port.failureCalls, 0);
      expect(ends, hasLength(1));
    });
  });
}
