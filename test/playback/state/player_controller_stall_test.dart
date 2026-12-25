import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/domain/sleep_stop_policy.dart';

import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

RemoteFailure _failure(RemoteFailureKind kind) =>
    RemoteFailure(kind, installId: 'inst-1', sourceName: 'Zing');

Duration _s(int n) => Duration(seconds: n);

void main() {
  late FakeRemotePlayback port;
  late Harness h;
  late List<TrackEnd> ends;

  Future<void> make({int remote = 3, int locals = 0}) async {
    port = FakeRemotePlayback();
    h = await Harness.create(
      tracks: locals,
      remoteTracks: remote,
      remote: port,
    );
    addTearDown(h.close);
    ends = [];
    h.c.trackEnds.listen(ends.add);
  }

  Future<void> settle() async {
    await h.settle();
    await h.settle();
  }

  /// Plays from the first entry, opened (no position tick yet).
  Future<EngineToken> open() async {
    await h.play();
    await settle();
    final token = h.loadedToken;
    h.engine.emit(EngineLoaded(token, _s(200)));
    await settle();
    return token;
  }

  Future<EngineToken> playAt(Duration at) async {
    final token = await open();
    h.engine.tickPosition(at);
    await settle();
    return token;
  }

  group('stall check', () {
    test('runs from the load, before any tick; local entries never', () async {
      await make();
      await open();
      expect(h.stallTicker.active, 1);

      final local = await Harness.create(tracks: 2);
      addTearDown(local.close);
      await local.play();
      await local.settle();
      local.engine.emit(EngineLoaded(local.loadedToken, _s(100)));
      await local.settle();
      expect(local.stallTicker.active, 0);
      await local.advanceStall(_s(30));
      expect(local.engine.loads, hasLength(1));
    });

    test('before the file opened: never asks', () async {
      await make();
      await h.play();
      await settle();
      await h.advanceStall(_s(120));
      expect(port.failureCalls, 0);
      expect(h.notices, isEmpty);
      expect(h.c.intent, PlayIntent.playing);
    });

    test('asks the port only after 5 s without progress', () async {
      await make();
      await playAt(_s(60));
      await h.advanceStall(_s(4));
      expect(port.failureCalls, 0);
      await h.advanceStall(_s(1));
      expect(port.failureCalls, 1);
    });

    test('progress keeps it quiet', () async {
      await make();
      await playAt(_s(60));
      for (var i = 1; i <= 20; i++) {
        h.engine.tickPosition(_s(60 + i));
        await h.advanceStall(_s(1));
      }
      expect(port.failureCalls, 0);
    });

    test('no record: asks again 5 s later, nothing else happens', () async {
      await make();
      await playAt(_s(60));
      await h.advanceStall(_s(5));
      await h.advanceStall(_s(3));
      expect(port.failureCalls, 1);
      await h.advanceStall(_s(2));
      expect(port.failureCalls, 2);
      expect(h.notices, isEmpty);
      expect(h.c.intent, PlayIntent.playing);
    });

    test('track-class record: failed notice, the next entry loads', () async {
      await make();
      port.failures[h.remoteUri(0)] = RemoteFailure(
        RemoteFailureKind.track,
        installId: 'inst-1',
        sourceName: 'Zing',
        code: 'http-403',
      );
      await playAt(_s(60));
      await h.advanceStall(_s(5));
      expect(h.notices.whereType<TrackFailed>().single.title, 'Shape of You');
      expect(h.c.queueState.current, 1);
      expect(h.engine.loads, hasLength(2));
      expect(ends, isEmpty);
    });

    test('network record: paused at the furthest position', () async {
      await make();
      port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.offline);
      await playAt(_s(60));
      await h.advanceStall(_s(5));
      expect(h.notices.single, isA<PausedOffline>());
      expect(h.c.intent, PlayIntent.paused);
      expect(h.c.queueState.current, 0);
      expect(h.settings.read(positionMsSetting.key), 60000);
      expect(ends, isEmpty);
    });

    test('50 s with no record: source busy pause at the position', () async {
      await make();
      await playAt(_s(60));
      for (var i = 0; i < 9; i++) {
        await h.advanceStall(_s(5));
      }
      expect(h.notices, isEmpty);
      await h.advanceStall(_s(5));
      expect(h.notices.single, isA<PausedSourceBusy>());
      expect(h.c.intent, PlayIntent.paused);
      expect(h.c.queueState.current, 0);
      expect(h.settings.read(positionMsSetting.key), 60000);
    });

    test('near the end with a record: one natural end, none after', () async {
      await make();
      port.failures[h.remoteUri(0)] = RemoteFailure(
        RemoteFailureKind.track,
        installId: 'inst-1',
        sourceName: 'Zing',
      );
      final token = await playAt(_s(198));
      await h.advanceStall(_s(5));
      expect(h.c.queueState.current, 1);
      expect(h.notices.whereType<TrackFailed>(), isEmpty);
      expect(ends, hasLength(1));

      // The engine's own end of the old file arrives late.
      h.engine.emit(EngineEnded(token));
      await settle();
      expect(ends, hasLength(1));
      expect(h.c.queueState.current, 1);
    });

    test('a user next queued before the stall task wins', () async {
      await make();
      await playAt(_s(60));
      h.stallMs += 5000;
      final next = h.c.next();
      h.stallTicker.fire();
      await next;
      await settle();
      expect(port.failureCalls, 0);
      expect(h.c.queueState.current, 1);
      expect(h.engine.loads, hasLength(2));
      expect(h.notices, isEmpty);
    });

    test('two ticks while the port is asked make one ask', () async {
      await make();
      port.failureNever = true;
      await playAt(_s(60));
      h.stallMs += 5000;
      h.stallTicker.fire();
      h.stallMs += 5000;
      h.stallTicker.fire();
      await pumpEventQueue();
      expect(port.failureCalls, 1);
      h.failureTicker.fire();
      await settle();
    });

    test('pause stops the ticker; resume restarts the clock', () async {
      await make();
      await playAt(_s(60));
      await h.c.pause();
      await settle();
      await h.advanceStall(_s(600));
      expect(h.stallTicker.active, 0);

      await h.c.play();
      await settle();
      expect(h.stallTicker.active, 1);
      await h.advanceStall(_s(4));
      expect(port.failureCalls, 0);
      await h.advanceStall(_s(1));
      expect(port.failureCalls, 1);
    });

    test('a seek restarts the clock', () async {
      await make();
      await playAt(_s(60));
      await h.advanceStall(_s(4));
      await h.c.seek(_s(120));
      await settle();
      await h.advanceStall(_s(4));
      expect(port.failureCalls, 0);
    });

    test('dispose cancels the ticker; a late fire does nothing', () async {
      await make();
      await playAt(_s(60));
      await h.c.dispose();
      expect(h.stallTicker.active, 0);
      h.stallMs += 60000;
      h.stallTicker.fire();
      expect(port.failureCalls, 0);
    });
  });

  group('start lost', () {
    void expectPausedAtStart(int current, {int askedBefore = 0}) {
      expect(h.notices.whereType<PausedOffline>(), hasLength(1));
      expect(h.c.intent, PlayIntent.paused);
      expect(h.c.queueState.current, current);
      expect(h.settings.read(positionMsSetting.key), 0);
      expect(
        port.failureCalls,
        askedBefore,
        reason: 'the 5 s rule did not run',
      );
    }

    test('an opened song with no position yet: paused at 0:00', () async {
      await make();
      final token = await open();
      // The kept window was heard: the position moved before it stopped.
      h.engine.tickPosition(_s(2));
      await settle();
      expect(h.c.queueState.current, 0);
      port.lost[h.remoteUri(0)] = _failure(RemoteFailureKind.offline);
      await h.advanceStall(_s(1));
      expectPausedAtStart(0);
      expect(token, isNotNull);
    });

    test('a file that never opened: paused at 0:00 on a tick', () async {
      await make();
      await h.play();
      await settle();
      expect(h.stallTicker.active, 1);
      port.lost[h.remoteUri(0)] = _failure(RemoteFailureKind.offline);
      await h.advanceStall(_s(1));
      expectPausedAtStart(0);
    });

    test('after a natural advance: the new entry, at its start', () async {
      await make();
      await open();
      h.engine.emit(
        EngineAdvanced(h.engine.nexts.where((n) => n != null).last!.token),
      );
      await settle();
      expect(h.c.queueState.current, 1);
      // The advance itself asked for the old file's record once.
      final asked = port.failureCalls;
      port.lost[h.remoteUri(1)] = _failure(RemoteFailureKind.offline);
      await h.advanceStall(_s(1));
      expectPausedAtStart(1, askedBefore: asked);
    });

    test('nothing lost: the question is asked, nothing happens', () async {
      await make();
      await open();
      await h.advanceStall(_s(1));
      await h.advanceStall(_s(1));
      expect(port.startLostCalls, greaterThanOrEqualTo(2));
      expect(h.notices, isEmpty);
      expect(h.c.intent, PlayIntent.playing);
    });

    test('a user next queued before the check wins', () async {
      await make();
      await open();
      port.lost[h.remoteUri(0)] = _failure(RemoteFailureKind.offline);
      final next = h.c.next();
      h.stallMs += 1000;
      h.stallTicker.fire();
      await next;
      await settle();
      expect(h.c.queueState.current, 1);
      expect(h.notices, isEmpty);
    });

    test('a paused player asks nothing', () async {
      await make();
      await open();
      await h.c.pause();
      await settle();
      port.lost[h.remoteUri(0)] = _failure(RemoteFailureKind.offline);
      await h.advanceStall(_s(5));
      expect(h.notices, isEmpty);
    });

    test('the kept window dropped after 60 s: still paused at 0:00', () async {
      await make();
      await h.play();
      await settle();
      await h.advanceStall(_s(60));
      expect(h.notices, isEmpty);
      port.lost[h.remoteUri(0)] = _failure(RemoteFailureKind.offline);
      await h.advanceStall(_s(1));
      expectPausedAtStart(0);
    });

    for (final repeat in [RepeatMode.off, RepeatMode.all]) {
      test('[online, online, local] with repeat ${repeat.name}: a song '
          'nobody chose passes on to the local one, once', () async {
        await make(remote: 2, locals: 1);
        await h.c.setRepeat(repeat);
        await open();
        h.engine.tickPosition(_s(190));
        await settle();
        h.engine.emit(
          EngineAdvanced(h.engine.nexts.where((n) => n != null).last!.token),
        );
        await settle();
        expect(h.c.queueState.current, 1);
        port.lost[h.remoteUri(1)] = _failure(RemoteFailureKind.offline);
        await h.advanceStall(_s(1));
        await h.advanceStall(_s(5));
        expect(h.c.queueState.current, 2);
        expect(h.c.intent, PlayIntent.playing);
        expect(h.notices.whereType<PausedOffline>(), isEmpty);
        expect(h.notices.whereType<TrackSkipped>().single.count, 1);
        expect(
          h.engine.loads.where((l) => l.path.endsWith('.mp3')),
          hasLength(1),
        );
      });
    }

    test('repeat one: the song again, then lost, stops at 0:00', () async {
      await make(remote: 1);
      await h.c.setRepeat(RepeatMode.one);
      final first = await open();
      h.engine.tickPosition(_s(199));
      await settle();
      h.engine.emit(EngineEnded(first));
      await settle();
      expect(h.engine.loads, hasLength(2));
      h.engine.emit(EngineLoaded(h.loadedToken, _s(200)));
      await settle();
      h.engine.tickPosition(_s(2));
      await settle();
      port.lost[h.remoteUri(0)] = _failure(RemoteFailureKind.offline);
      await h.advanceStall(_s(1));
      expectPausedAtStart(0);
    });

    test('a local song then a remote one: the ticker starts at the '
        'promote', () async {
      port = FakeRemotePlayback();
      h = await Harness.create(tracks: 1, remoteTracks: 1, remote: port);
      addTearDown(h.close);
      await h.c.playTracks(
        [h.tracks[1], h.tracks[0]],
        startIndex: 0,
        shuffle: false,
        context: ctx,
      );
      await settle();
      h.engine.emit(EngineLoaded(h.loadedToken, _s(100)));
      await settle();
      expect(h.stallTicker.active, 0, reason: 'a local song needs none');
      h.engine.emit(
        EngineAdvanced(h.engine.nexts.where((n) => n != null).last!.token),
      );
      await settle();
      expect(h.c.queueState.current, 1);
      expect(h.stallTicker.active, 1);
      port.lost[h.remoteUri(0)] = _failure(RemoteFailureKind.offline);
      await h.advanceStall(_s(1));
      expect(h.notices.whereType<PausedOffline>(), hasLength(1));
      expect(h.c.queueState.current, 1);
    });

    test('a port that throws is logged, never escapes the timer', () async {
      await make();
      await open();
      port.startLostThrows = StateError('boom');
      await h.advanceStall(_s(1));
      await h.advanceStall(_s(1));
      expect(h.notices, isEmpty);
      expect(h.c.intent, PlayIntent.playing);
    });
  });
}
