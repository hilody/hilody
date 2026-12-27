import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/track_title_lookup.dart';
import 'package:hilody/src/playback/domain/playback_views.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/domain/queue_logic.dart';
import 'package:hilody/src/playback/domain/sleep_stop_policy.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';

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
  bool stopsAfterCurrent(QueueState queue) => false;

  @override
  void trackEnded() => ended++;
}

/// Title lookup that signals when a read starts and holds it until released.
class _HeldTitles implements TrackTitleLookup {
  _HeldTitles(this._real, this._reading, this._release);

  final TrackTitleLookup _real;
  final Completer<void> _reading;
  final Future<void> _release;

  @override
  Future<String> titleOf(TrackId id) async {
    if (!_reading.isCompleted) _reading.complete();
    await _release;
    return _real.titleOf(id);
  }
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
    TrackTitleLookup Function(TrackTitleLookup real)? wrapTitles,
  }) async {
    port = FakeRemotePlayback();
    h = await Harness.create(
      tracks: locals,
      remoteTracks: remote,
      remote: port,
      remoteDurationMs: durationMs,
      wrapTitles: wrapTitles,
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
      final opens = port.openOptionsCalls;
      final hands = h.engine.nexts.length;

      h.engine.emit(EngineAdvanced(next));
      await settle();

      expect(
        port.openOptionsCalls,
        opens,
        reason: 'the stream is not reopened',
      );
      expect(
        h.engine.nexts.skip(hands).where((n) => n?.token == next),
        isEmpty,
        reason: 'the entry mpv plays is not handed again',
      );
      expect(h.engine.loads, hasLength(1), reason: 'mpv keeps playing it');
      expect(h.c.queueState.current, 1);
      expect(h.c.intent, PlayIntent.playing);
      final failed = h.notices.whereType<TrackFailed>().single;
      expect(failed.title, 'Shape of You');
      expect(failed.code, 'http-403');
      expect(ends, isEmpty);
      expect(policy.ended, 0);
    });

    test(
      'advance keeps the engine move: the cut entry is marked bad',
      () async {
        await make(remote: 2);
        await h.c.setRepeat(RepeatMode.all);
        port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
        await playAt(_s(60));
        final hands = h.engine.nexts.length;

        h.engine.emit(EngineAdvanced(handed()));
        await settle();

        expect(h.c.queueState.current, 1);
        expect(
          h.engine.nexts.skip(hands).where((n) => n?.token.entryId == 0),
          isEmpty,
          reason: 'the loop does not hand the cut entry back',
        );
        expect(
          h.engine.nexts.skip(hands).whereType<EngineMedia>(),
          isEmpty,
          reason: 'the only other entry is the cut one',
        );
      },
    );

    test(
      'kept advance: the failed notice comes before the skip notice',
      () async {
        await make(remote: 1, locals: 2);
        // The entry after the cut one cannot play: it is passed over.
        await h.markMissing(h.tracks[1]);
        port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
        await playAt(_s(60));
        final next = handed();

        h.engine.emit(EngineAdvanced(next));
        await settle();

        final failed = h.notices.indexWhere((n) => n is TrackFailed);
        final skipped = h.notices.indexWhere((n) => n is TrackSkipped);
        expect(failed, isNonNegative, reason: '${h.notices}');
        expect(skipped, isNonNegative, reason: '${h.notices}');
        expect(failed, lessThan(skipped), reason: '${h.notices}');
      },
    );

    test(
      'ticks of the next file while the title is read are not the cut entry\'s',
      () async {
        final release = Completer<void>();
        final reading = Completer<void>();
        await make(
          wrapTitles: (real) => _HeldTitles(real, reading, release.future),
        );
        port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
        final positions = <PlaybackPosition>[];
        h.c.position.listen(positions.add);
        await playAt(_s(60));
        final cutEntry = h.c.queueState.items.first.entryId;
        final next = handed();
        positions.clear();

        h.engine.emit(EngineAdvanced(next));
        await reading.future;
        // mpv already plays the next file and reports positions.
        for (var i = 1; i <= 5; i++) {
          h.engine.tickPosition(Duration(milliseconds: 100 * i));
          await Future<void>.delayed(Duration.zero);
        }
        release.complete();
        await settle();

        expect(
          positions.where((p) => p.entryId == cutEntry),
          isEmpty,
          reason: 'no position of the next file under the cut entry',
        );
        expect(h.notices.whereType<TrackFailed>(), hasLength(1));
      },
    );

    test('the listen of the cut entry closes at the listened time', () async {
      await make();
      await h.play();
      await settle();
      final first = h.loadedToken;
      port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
      h.engine.emit(EngineLoaded(first, _s(200)));
      await settle();
      for (var at = 0; at <= 120; at += 30) {
        h.mono = _s(at);
        h.engine.tickPosition(_s(at));
        await settle();
      }
      final next = handed();
      h.engine.emit(EngineAdvanced(next));
      // The next file's first ticks, with its own clock.
      h.mono = _s(121);
      h.engine.tickPosition(const Duration(milliseconds: 200));
      await settle();
      h.mono = _s(125);
      h.engine.tickPosition(const Duration(seconds: 4));
      await settle();
      await settle();

      final rows = await h.db
          .customSelect('SELECT listened_ms FROM play_log')
          .get();
      expect(rows, hasLength(1));
      expect(rows.single.read<int>('listened_ms'), 120000);
    });

    test(
      'a cut that is the third of a run pauses though mpv moved on',
      () async {
        await make(remote: 6);
        port.fallback = _failure(RemoteFailureKind.track);
        await h.play();
        await settle();
        for (var i = 0; i < 2; i++) {
          final t = h.loadedToken;
          h.engine.emit(EngineLoaded(t, _s(200)));
          await settle();
          h.engine.tickPosition(_s(30));
          await settle();
          h.engine.emit(EngineEnded(t));
          await settle();
        }
        final t = h.loadedToken;
        h.engine.emit(EngineLoaded(t, _s(200)));
        await settle();
        h.engine.tickPosition(_s(30));
        await settle();

        h.engine.emit(EngineAdvanced(handed()));
        await settle();

        expect(h.notices.whereType<TrackFailed>(), hasLength(2));
        expect(h.notices.last, isA<PausedSourceBusy>());
        expect(h.c.intent, PlayIntent.paused);
        expect(h.c.queueState.current, 2, reason: 'paused on the cut entry');
        expect(ends, isEmpty);
      },
    );

    test('a user play after a pause starts the count of cuts over', () async {
      await make(remote: 8);
      port.fallback = _failure(RemoteFailureKind.track);
      await h.play();
      await settle();
      Future<void> cutCurrent() async {
        final t = h.loadedToken;
        h.engine.emit(EngineLoaded(t, _s(200)));
        await settle();
        h.engine.tickPosition(_s(30));
        await settle();
        h.engine.emit(EngineEnded(t));
        await settle();
      }

      // One track cut counts 1. A network cut then pauses without touching
      // that count; only the user's play starts it over.
      await cutCurrent();
      port.fallback = _failure(RemoteFailureKind.offline);
      await cutCurrent();
      expect(h.notices.last, isA<PausedOffline>());
      port.fallback = _failure(RemoteFailureKind.track);
      await h.c.play();
      await settle();
      h.notices.clear();

      // Two more track cuts: without the start-over they would be the second
      // and third in a row and pause as busy.
      await cutCurrent();
      await cutCurrent();
      expect(h.notices.whereType<PausedSourceBusy>(), isEmpty);
      expect(h.notices.whereType<TrackFailed>(), hasLength(2));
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
    test('a refused handshake mid-song pauses on it, no skip', () async {
      await make();
      port.fallback = _failure(
        RemoteFailureKind.track,
        cause: RemoteFailureCause.insecure,
      );
      final first = await playAt(_s(60));
      h.engine.emit(EngineEnded(first));
      await settle();

      expect(h.notices.single, isA<PausedSourceBusy>());
      expect(h.c.intent, PlayIntent.paused);
      expect(h.c.queueState.current, 0);
      expect(h.settings.read(positionMsSetting.key), 60000);
      expect(h.engine.loads, hasLength(1));
    });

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

    test('no engine length: the row duration decides the margin', () async {
      await make(durationMs: 180000);
      port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
      final first = await playAt(_s(176), length: Duration.zero);
      h.engine.emit(EngineEnded(first));
      await settle();
      expect(h.notices.whereType<TrackFailed>(), isEmpty);
      expect(ends, hasLength(1));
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
