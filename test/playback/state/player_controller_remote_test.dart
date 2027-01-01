import 'dart:async';

import 'package:drift/drift.dart' show Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/database/database.dart';
import 'package:hilody/src/media/domain/play_context.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_failure.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/playback/domain/sleep_stop_policy.dart';

import '../../database/support/test_db.dart';
import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

RemoteFailure _failure(
  RemoteFailureKind kind, {
  DateTime? until,
  Duration? pauseLength,
  String? code,
  RemoteFailureCause? cause,
}) => RemoteFailure(
  kind,
  installId: 'inst-1',
  sourceName: 'Zing',
  until: until,
  pauseLength: pauseLength,
  code: code,
  cause: cause,
);

Future<Harness> _make(
  FakeRemotePlayback port, {
  int remote = 4,
  int locals = 0,
}) async {
  final h = await Harness.create(
    tracks: locals,
    remoteTracks: remote,
    remote: port,
  );
  addTearDown(h.close);
  return h;
}

Future<void> _settle(Harness h) async {
  await h.settle();
  await h.settle();
}

void main() {
  group('a source that will not play the song', () {
    for (final (cause, kind) in [
      (RemoteFailureCause.restricted, PlayFailureKind.restricted),
      (RemoteFailureCause.live, PlayFailureKind.live),
    ]) {
      test('${kind.name}: the asked song stops, with no retry', () async {
        final port = FakeRemotePlayback()
          ..fallback = _failure(RemoteFailureKind.track, cause: cause);
        final h = await _make(port);
        h.engine.failEveryRemoteLoad = true;

        await h.play();
        await _settle(h);

        final stop = h.notices.single as StoppedAtFailure;
        expect(stop.failure.kind, kind);
        expect(stop.retry, isNull);
        expect(h.engine.remoteLoads, 1);
        expect(h.c.queueState.current, 0);
      });

      test('${kind.name}: three in a row stop playback', () async {
        final port = FakeRemotePlayback()
          ..fallback = _failure(RemoteFailureKind.track, cause: cause);
        final h = await _make(port, remote: 5);
        await h.playUnasked();
        await _settle(h);
        for (var i = 0; i < 3; i++) {
          h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
          await _settle(h);
        }

        final skipped = h.notices.whereType<TrackFailed>().last;
        expect((skipped.cause, skipped.count), (cause, 2));
        final stop = h.notices.last as StoppedAtFailure;
        expect((stop.failure.kind, stop.inRow), (kind, 3));
        expect(h.c.queueState.current, 2);
      });
    }

    test('songs two sources refuse are not blamed on the first one', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port);
      for (final (i, install) in ['inst-1', 'inst-2'].indexed) {
        port.failures[h.remoteUri(i)] = RemoteFailure(
          RemoteFailureKind.track,
          installId: install,
          sourceName: install,
          cause: RemoteFailureCause.restricted,
        );
      }
      await h.playUnasked();
      await _settle(h);
      for (var i = 0; i < 2; i++) {
        h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
        await _settle(h);
      }

      final skipped = h.notices.whereType<TrackSkipped>().last;
      expect((skipped.reason, skipped.count), (null, 2));
    });
  });

  group('offline pause', () {
    test('200 entries, every load fails: one load, one notice', () async {
      final port = FakeRemotePlayback()
        ..fallback = _failure(RemoteFailureKind.offline);
      final h = await _make(port, remote: 200);
      h.engine.failEveryRemoteLoad = true;

      await h.play();
      await _settle(h);

      expect(h.notices, hasLength(1));
      expect(h.notices.single, isA<PausedOffline>());
      expect(h.c.queueState.current, 0);
      expect(h.c.intent, PlayIntent.paused);
      expect(h.engine.remoteLoads, 1);
      expect(h.engine.remoteNexts, 1);
      expect(port.failureCalls, 1);
      expect(h.engine.commands.last, 'stop');

      // The same entry keeps draining: still no load, no notice.
      await h.c.setRepeat(h.c.queueState.repeat);
      await _settle(h);
      expect(h.engine.remoteLoads, 1);
      expect(h.notices, hasLength(1));

      // The user moves on: the block ends, but the intent stays paused, so
      // nothing opens.
      await h.c.next();
      await _settle(h);
      expect(h.c.queueState.current, 1);
      expect(h.engine.remoteLoads, 1);
      expect(h.notices, hasLength(1));

      // Play starts exactly one load; it fails the same way.
      await h.c.play();
      await _settle(h);
      expect(h.engine.remoteLoads, 2);
      expect(h.notices, hasLength(2));
      expect(h.notices.last, isA<PausedOffline>());
      expect(h.notices.whereType<TrackFailed>(), isEmpty);
      expect(h.c.queueState.current, 1);
      expect(h.c.intent, PlayIntent.paused);
      await _settle(h);
      expect(h.engine.remoteLoads, 2, reason: 'no load after the pause');

      // Nothing was marked bad: the first entry is tried again, not skipped.
      await h.c.previous();
      await h.c.play();
      await _settle(h);
      expect(h.c.queueState.current, 0);
      expect(h.engine.remoteLoads, 3);
      expect(h.notices.whereType<TrackSkipped>(), isEmpty);
    });
  });

  group('songs stored whole', () {
    Future<void> fail(Harness h) async {
      h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
      await _settle(h);
    }

    for (final stored in [true, false]) {
      test('the network gives up: playback '
          '${stored ? 'goes on at the next stored song' : 'pauses'}', () async {
        final port = FakeRemotePlayback()
          ..fallback = _failure(RemoteFailureKind.offline)
          ..cached.addAll({if (stored) 'r1'});
        final h = await _make(port, remote: 2);
        await h.playUnasked();
        await _settle(h);

        await fail(h);

        expect(h.c.queueState.current, stored ? 1 : 0);
        expect(h.c.intent, stored ? PlayIntent.playing : PlayIntent.paused);
        expect(h.notices.whereType<PausedOffline>(), hasLength(stored ? 0 : 1));
      });
    }

    test(
      'stored songs that all fail are each tried once, then it pauses',
      () async {
        final port = FakeRemotePlayback()
          ..fallback = _failure(RemoteFailureKind.offline)
          ..cached.addAll({'r0', 'r1'});
        final h = await _make(port, remote: 2);
        await h.playUnasked();
        await h.c.setRepeat(RepeatMode.all);
        await _settle(h);

        await fail(h);
        expect(h.c.queueState.current, 1);
        await fail(h);

        expect(h.c.intent, PlayIntent.paused);
        expect(h.notices.whereType<PausedOffline>(), hasLength(1));
      },
    );

    /// The current song opens, plays to its end and the queue moves on.
    Future<void> hear(Harness h) async {
      final token = h.loadedToken;
      h.engine.emit(EngineLoaded(token, const Duration(seconds: 100)));
      await _settle(h);
      h.engine.tickPosition(const Duration(seconds: 99));
      await _settle(h);
      h.engine.emit(EngineEnded(token));
      await _settle(h);
    }

    test('a lost song that has opened since is chosen again', () async {
      final port = FakeRemotePlayback()
        ..fallback = _failure(RemoteFailureKind.offline)
        ..cached.addAll({'r0', 'r1'});
      final h = await _make(port, remote: 2);
      await h.playUnasked();
      await h.c.setRepeat(RepeatMode.all);
      await _settle(h);
      await fail(h);
      expect(h.c.queueState.current, 1);

      await hear(h);
      expect(h.c.queueState.current, 0);
      await hear(h);
      expect(h.c.queueState.current, 1);
      await fail(h);

      expect(h.c.queueState.current, 0);
      expect(h.c.intent, PlayIntent.playing);
    });

    test('a press of play forgets which songs were lost', () async {
      final port = FakeRemotePlayback()
        ..fallback = _failure(RemoteFailureKind.offline)
        ..cached.addAll({'r0', 'r1', 'r2'});
      final h = await _make(port, remote: 3);
      await h.playUnasked();
      await h.c.setRepeat(RepeatMode.all);
      await _settle(h);
      await fail(h);
      await fail(h);
      await fail(h);
      expect(h.c.intent, PlayIntent.paused);

      await h.c.play();
      await _settle(h);
      await hear(h);
      expect(h.c.queueState.current, 0);
      await fail(h);

      // r1 has not opened again: only the press of play gave it another try.
      expect(h.c.queueState.current, 1);
    });

    for (final stored in [true, false]) {
      test('a rate limit ${stored ? 'does not hold' : 'holds'} a '
          '${stored ? 'stored' : 'streamed'} song', () async {
        final port = FakeRemotePlayback()
          ..cached.addAll({if (stored) 'r1', if (stored) 'r2'});
        final h = await _make(port, remote: 3);
        port.fallback = _failure(
          RemoteFailureKind.rateLimited,
          until: DateTime.fromMillisecondsSinceEpoch(h.now + 3600000),
          pauseLength: const Duration(hours: 1),
        );
        await h.play();
        await _settle(h);
        await fail(h);
        expect(h.c.intent, PlayIntent.paused);
        final loads = h.engine.remoteLoads;
        final nexts = h.engine.remoteNexts;

        await h.c.next();
        await h.c.play();
        await _settle(h);

        expect(h.engine.remoteLoads, loads + (stored ? 1 : 0));
        expect(h.engine.remoteNexts, stored ? greaterThan(nexts) : nexts);
      });
    }
  });

  test('a network mark goes when another song becomes current', () async {
    final port = FakeRemotePlayback()
      ..fallback = _failure(RemoteFailureKind.offline);
    final h = await _make(port, remote: 2);
    h.engine.failEveryRemoteLoad = true;
    await h.play();
    await _settle(h);
    expect(
      (await h.c.failures.first)[h.tracks[0]]?.kind,
      PlayFailureKind.offline,
    );

    await h.c.next();
    await _settle(h);
    expect(await h.c.failures.first, isEmpty);
  });

  test('a refused handshake mark goes when the queue moves on', () async {
    final port = FakeRemotePlayback();
    final h = await _make(port, remote: 2);
    port.failures[h.remoteUri(0)] = _failure(
      RemoteFailureKind.track,
      cause: RemoteFailureCause.insecure,
    );
    h.engine.failEveryRemoteLoad = true;
    await h.play();
    await _settle(h);
    await h.c.next();
    await _settle(h);
    expect((await h.c.failures.first)[h.tracks[0]], isNull);
  });

  group('rate limit', () {
    test('lifts only by the clock; busy and retry load once each', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 3);
      final start = h.now;
      const length = Duration(minutes: 15);
      port.failures[h.remoteUri(0)] = _failure(
        RemoteFailureKind.rateLimited,
        until: DateTime.fromMillisecondsSinceEpoch(
          start + length.inMilliseconds,
        ),
        pauseLength: length,
      );
      h.engine.failEveryRemoteLoad = true;

      await h.play();
      await _settle(h);
      final first = h.notices.single as PausedRateLimited;
      expect(first.remaining, length);
      expect(first.pauseLength, length);
      expect(h.engine.remoteLoads, 1);

      await _settle(h);
      expect(h.engine.remoteLoads, 1);

      // Play during the pause: the notice shows again, nothing loads.
      h.now = start + 60000;
      await h.c.play();
      await _settle(h);
      expect(h.engine.remoteLoads, 1);
      expect(h.notices, hasLength(2));
      expect(
        (h.notices.last as PausedRateLimited).remaining,
        length - const Duration(minutes: 1),
      );

      // The wall clock ends it: one load of the same entry.
      h.now = start + length.inMilliseconds;
      port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.busy);
      await h.c.play();
      await _settle(h);
      expect(h.engine.remoteLoads, 2);
      // The notice names the run that failed.
      final busy = h.notices.last as PausedSourceBusy;
      expect(
        busy.songId,
        port.refs.firstWhere((r) => r.installId == busy.installId).locator,
      );
      expect(h.c.queueState.current, 0);

      // The notice's retry is one new load.
      (h.notices.last as PausedSourceBusy).retry();
      await _settle(h);
      expect(h.engine.remoteLoads, 3);
      expect(h.notices.last, isA<PausedSourceBusy>());
    });

    test('a clock that jumps back does not stretch the pause', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 2);
      final start = h.now;
      const length = Duration(minutes: 15);
      port.failures[h.remoteUri(0)] = _failure(
        RemoteFailureKind.rateLimited,
        until: DateTime.fromMillisecondsSinceEpoch(
          start + length.inMilliseconds,
        ),
        pauseLength: length,
      );
      h.engine.failEveryRemoteLoad = true;
      await h.play();
      await _settle(h);

      h.now = start - const Duration(hours: 1).inMilliseconds;
      await h.c.play();
      await _settle(h);
      final again = h.notices.last as PausedRateLimited;
      expect(again.remaining, lessThanOrEqualTo(length));

      // It still ends one pause length after the jump.
      h.now += length.inMilliseconds;
      h.engine.failEveryRemoteLoad = false;
      await h.c.play();
      await _settle(h);
      expect(h.engine.remoteLoads, 2);
    });

    test('a rate limit without an end pauses for a minute', () async {
      final port = FakeRemotePlayback()
        ..fallback = _failure(RemoteFailureKind.rateLimited);
      final h = await _make(port, remote: 2);
      final start = h.now;
      h.engine.failEveryRemoteLoad = true;
      await h.play();
      await _settle(h);
      expect(
        (h.notices.single as PausedRateLimited).remaining,
        const Duration(minutes: 1),
      );
      h.now = start + 61000;
      await h.c.play();
      await _settle(h);
      expect(h.engine.remoteLoads, 2);
    });
  });

  group('removal', () {
    test(
      'handed next removed with the plugin: re-resolve, grouped skip',
      () async {
        final port = FakeRemotePlayback();
        final h = await _make(port, remote: 2, locals: 2);
        await h.play();
        await _settle(h);
        final first = h.engine.loads.single.token;
        final handed = h.engine.nexts.last!.token;
        h.engine.emit(EngineLoaded(first, const Duration(seconds: 200)));
        await _settle(h);

        // The plugin goes away after the next was handed over.
        port.removed.add('inst-1');
        port.failures[h.remoteUri(1)] = _failure(
          RemoteFailureKind.sourceRemoved,
        );
        h.engine.emit(EngineAdvanced(handed));
        h.engine.emit(EngineFailed(handed, 'open failed'));
        await _settle(h);

        expect(h.notices, hasLength(1));
        final skipped = h.notices.single as TrackSkipped;
        expect(skipped.title, 'Blinding Lights');
        expect(skipped.reason, UnplayableReason.sourceRemoved);
        expect(skipped.count, 1);
        expect(h.engine.loads.last.path, '/music/t0.mp3');
        expect(h.engine.loads.last.remote, isFalse);
        expect(h.c.queueState.current, 2);
      },
    );

    test(
      'still a stream after the re-resolve: the track path decides',
      () async {
        final port = FakeRemotePlayback();
        final h = await _make(port, remote: 3);
        port.failures[h.remoteUri(0)] = _failure(
          RemoteFailureKind.sourceRemoved,
        );
        await h.playUnasked();
        await _settle(h);
        h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
        await _settle(h);
        // Re-resolved once: the same entry loads again, no notice yet.
        expect(h.engine.remoteLoads, 2);
        expect(h.notices, isEmpty);

        h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
        await _settle(h);
        final failed = h.notices.single as TrackFailed;
        expect(failed.title, 'Shape of You');
        expect(failed.cause, RemoteFailureCause.other);
        expect(h.c.queueState.current, 1);
      },
    );
  });

  group('track-level failures', () {
    test('three in a row stop at the third', () async {
      final port = FakeRemotePlayback()
        ..fallback = _failure(
          RemoteFailureKind.track,
          code: '403',
          cause: RemoteFailureCause.linkRefused,
        );
      final h = await _make(port, remote: 6);
      h.engine.failEveryRemoteLoad = true;

      await h.playUnasked();
      await _settle(h);

      final failed = h.notices.whereType<TrackFailed>().toList();
      expect(failed, hasLength(2));
      expect(failed.first.sourceName, 'Zing');
      expect(failed.first.cause, RemoteFailureCause.linkRefused);
      expect(failed.first.code, '403');
      expect((h.notices.last as StoppedAtFailure).inRow, 3);
      expect(h.notices, hasLength(3));
      expect(h.c.queueState.current, 2);
      expect(h.c.intent, PlayIntent.paused);
      final loads = h.engine.remoteLoads;

      await _settle(h);
      expect(h.engine.remoteLoads, loads, reason: 'no load after the pause');
    });

    test('consecutive gone skips from one source keep the first skipped song title and count', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 3);
      port.failures[h.remoteUri(0)] = _failure(
        RemoteFailureKind.track,
        cause: RemoteFailureCause.gone,
      );
      port.failures[h.remoteUri(1)] = _failure(
        RemoteFailureKind.track,
        cause: RemoteFailureCause.gone,
      );
      await h.playUnasked();
      await _settle(h);

      // First gone track fails -> emits TrackFailed(title: Shape of You, count: 1).
      h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
      await _settle(h);
      // Second gone track fails -> combines with the first so the toast still
      // names Shape of You with count: 2 rather than overwriting it.
      h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
      await _settle(h);

      final failed = h.notices.whereType<TrackFailed>().toList();
      expect(failed, hasLength(2));
      expect(failed.first.title, 'Shape of You');
      expect(failed.first.cause, RemoteFailureCause.gone);
      expect(failed.first.count, 1);
      expect(failed.last.title, 'Shape of You');
      expect(failed.last.cause, RemoteFailureCause.gone);
      expect(failed.last.count, 2);
      expect(h.c.queueState.current, 2);
    });

    test('gone failure followed by an already-gone track from the same cloud account keeps the first gone title', () async {
      final port = _CloudPort();
      late TrackId t0, t1, t2;
      late Uri uri0;
      const originA = CloudOrigin('src:nav-a', kind: SourceKind.subsonic);
      final h = await Harness.create(
        tracks: 0,
        remote: port,
        prepare: (h) async {
          final srcId = await addSource(
            h.db,
            kind: SourceKind.subsonic,
            uid: originA.sourceUid,
            name: 'Navidrome',
            root: 'https://nav-a.example',
          );
          await addMount(h.db, srcId, root: 'https://nav-a.example');
          t0 = TrackId(
            await addTrack(
              h.db,
              srcId,
              locator: 'song-0',
              title: 'Shape of You',
              status: TrackStatus.remote,
            ),
          );
          t1 = TrackId(
            await addTrack(
              h.db,
              srcId,
              locator: 'song-1',
              title: 'Bare',
              status: TrackStatus.remote,
            ),
          );
          t2 = TrackId(
            await addTrack(
              h.db,
              srcId,
              locator: 'song-2',
              title: 'Playable',
              status: TrackStatus.remote,
            ),
          );
          await (h.db.update(h.db.tracks)..where((t) => t.id.equals(t1.value)))
              .write(const TracksCompanion(scanError: Value('cloud_gone')));
          uri0 = port.uriFor(originA, 'song-0');
          port.names[originA] = 'Navidrome';
          port.failures[uri0] = const RemoteFailure(
            RemoteFailureKind.track,
            origin: originA,
            sourceName: 'Navidrome',
            cause: RemoteFailureCause.gone,
            code: 'gone',
          );
        },
      );
      addTearDown(h.close);

      await h.c.playTracksForTool([t0, t1, t2], contextLabel: 'test');
      await _settle(h);
      h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
      await _settle(h);

      expect(h.notices.whereType<TrackSkipped>(), isEmpty);
      final failed = h.notices.whereType<TrackFailed>().toList();
      expect(failed.last.title, 'Shape of You');
      expect(failed.last.sourceName, 'Navidrome');
      expect(failed.last.cause, RemoteFailureCause.gone);
      expect(failed.last.count, 2);
      expect(h.c.queueState.current, 2);
    });

    test('a gone stream cut mid-song followed by an already-gone track keeps the first gone title', () async {
      final port = _CloudPort();
      late TrackId t0, t1, t2;
      late Uri uri0;
      const originA = CloudOrigin('src:nav-a', kind: SourceKind.subsonic);
      final h = await Harness.create(
        tracks: 0,
        remote: port,
        prepare: (h) async {
          final srcId = await addSource(
            h.db,
            kind: SourceKind.subsonic,
            uid: originA.sourceUid,
            name: 'Navidrome',
            root: 'https://nav-a.example',
          );
          await addMount(h.db, srcId, root: 'https://nav-a.example');
          t0 = TrackId(
            await addTrack(
              h.db,
              srcId,
              locator: 'song-0',
              title: 'Shape of You',
              status: TrackStatus.remote,
            ),
          );
          t1 = TrackId(
            await addTrack(
              h.db,
              srcId,
              locator: 'song-1',
              title: 'Bare',
              status: TrackStatus.remote,
            ),
          );
          t2 = TrackId(
            await addTrack(
              h.db,
              srcId,
              locator: 'song-2',
              title: 'Playable',
              status: TrackStatus.remote,
            ),
          );
          await (h.db.update(h.db.tracks)..where((t) => t.id.equals(t1.value)))
              .write(const TracksCompanion(scanError: Value('cloud_gone')));
          uri0 = port.uriFor(originA, 'song-0');
          port.names[originA] = 'Navidrome';
          port.failures[uri0] = const RemoteFailure(
            RemoteFailureKind.track,
            origin: originA,
            sourceName: 'Navidrome',
            cause: RemoteFailureCause.gone,
            code: 'gone',
          );
        },
      );
      addTearDown(h.close);

      await h.c.playTracks([
        t0,
        t1,
        t2,
      ], context: const PlayContext(PlayContextKind.songs));
      await _settle(h);
      final cut = h.loadedToken;
      h.engine.emit(EngineLoaded(cut, const Duration(minutes: 3)));
      await _settle(h);
      h.engine.tickPosition(const Duration(seconds: 30));
      await _settle(h);
      h.engine.emit(EngineEnded(cut));
      await _settle(h);

      expect(h.notices.whereType<TrackSkipped>(), isEmpty);
      final failed = h.notices.whereType<TrackFailed>().toList();
      expect(failed.last.title, 'Shape of You');
      expect(failed.last.sourceName, 'Navidrome');
      expect(failed.last.cause, RemoteFailureCause.gone);
      expect(failed.last.count, 2);
      expect(h.c.queueState.current, 2);
    });

    test('a gone stream cut mid-song that advances into a failing gone track keeps the first gone title and count', () async {
      final port = _CloudPort();
      late TrackId t0, t1, t2;
      late Uri uri0, uri1;
      const originA = CloudOrigin('src:nav-a', kind: SourceKind.subsonic);
      final h = await Harness.create(
        tracks: 0,
        remote: port,
        prepare: (h) async {
          final srcId = await addSource(
            h.db,
            kind: SourceKind.subsonic,
            uid: originA.sourceUid,
            name: 'Navidrome',
            root: 'https://nav-a.example',
          );
          await addMount(h.db, srcId, root: 'https://nav-a.example');
          t0 = TrackId(
            await addTrack(
              h.db,
              srcId,
              locator: 'song-0',
              title: 'Moon (m4a)',
              status: TrackStatus.remote,
            ),
          );
          t1 = TrackId(
            await addTrack(
              h.db,
              srcId,
              locator: 'song-1',
              title: 'Moon (opus)',
              status: TrackStatus.remote,
            ),
          );
          t2 = TrackId(
            await addTrack(
              h.db,
              srcId,
              locator: 'song-2',
              title: 'Moon (ogg)',
              status: TrackStatus.remote,
            ),
          );
          uri0 = port.uriFor(originA, 'song-0');
          uri1 = port.uriFor(originA, 'song-1');
          port.names[originA] = 'Navidrome';
          const gone = RemoteFailure(
            RemoteFailureKind.track,
            origin: originA,
            sourceName: 'Navidrome',
            cause: RemoteFailureCause.gone,
            code: 'gone',
          );
          port.failures[uri0] = gone;
          port.failures[uri1] = gone;
        },
      );
      addTearDown(h.close);

      await h.c.playTracks([
        t0,
        t1,
        t2,
      ], context: const PlayContext(PlayContextKind.songs));
      await _settle(h);
      final cut = h.loadedToken;
      final handed = h.engine.nexts.last!.token;
      h.engine.emit(EngineLoaded(cut, const Duration(minutes: 3)));
      await _settle(h);
      h.engine.tickPosition(const Duration(seconds: 30));
      await _settle(h);

      // Track 0 is cut mid-song as mpv advances to handed Track 1.
      h.engine.emit(EngineAdvanced(handed));
      await _settle(h);
      // Track 1 also fails as gone before loading -> must group under Track 0.
      h.engine.emit(EngineFailed(handed, 'open failed'));
      await _settle(h);

      expect(h.notices.whereType<TrackSkipped>(), isEmpty);
      final failed = h.notices.whereType<TrackFailed>().toList();
      expect(failed, hasLength(2));
      expect(failed.first.title, 'Moon (m4a)');
      expect(failed.first.count, 1);
      expect(failed.last.title, 'Moon (m4a)');
      expect(failed.last.sourceName, 'Navidrome');
      expect(failed.last.cause, RemoteFailureCause.gone);
      expect(failed.last.count, 2);
      expect(h.c.queueState.current, 2);
    });

    test('three consecutive gone failures stop at the third', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 4);
      for (var i = 0; i < 3; i++) {
        port.failures[h.remoteUri(i)] = _failure(
          RemoteFailureKind.track,
          cause: RemoteFailureCause.gone,
          code: 'gone',
        );
      }
      await h.playUnasked();
      await _settle(h);

      for (var i = 0; i < 3; i++) {
        h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
        await _settle(h);
      }

      expect(h.notices.whereType<PausedSourceBusy>(), isEmpty);
      expect(h.c.intent, PlayIntent.paused);
      expect(h.c.queueState.current, 2);
      expect(h.notices.whereType<TrackFailed>().last.count, 2);
    });

    test('Next to a gone last entry keeps the named gone toast without QueueEnd hiding it', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 2);
      port.failures[h.remoteUri(1)] = _failure(
        RemoteFailureKind.track,
        cause: RemoteFailureCause.gone,
        code: 'gone',
      );
      await h.play();
      await _settle(h);
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(minutes: 3)));
      await _settle(h);

      await h.c.next();
      await _settle(h);
      h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
      await _settle(h);

      expect(h.c.intent, PlayIntent.paused);
      expect(h.notices.whereType<QueueEnd>(), isEmpty);
      expect(h.notices.last, isA<StoppedAtFailure>());
      final last = h.notices.last as StoppedAtFailure;
      expect(last.title, 'Blinding Lights');
      expect(last.failure.cause, RemoteFailureCause.gone);
    });

    test('two gone failures leave the good entry after them playing', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 3);
      for (var i = 0; i < 2; i++) {
        port.failures[h.remoteUri(i)] = _failure(
          RemoteFailureKind.track,
          cause: RemoteFailureCause.gone,
          code: 'gone',
        );
      }
      await h.playUnasked();
      await _settle(h);
      for (var i = 0; i < 2; i++) {
        h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
        await _settle(h);
      }

      expect(h.notices.whereType<PausedSourceBusy>(), isEmpty);
      expect(h.c.intent, PlayIntent.playing);
      expect(h.c.queueState.current, 2);
    });

    test('gone failure followed by a local missing file or another account uses neutral wording', () async {
      final port = _CloudPort();
      late TrackId subA0, localMissing, subA1, subB0, playable;
      const originA = CloudOrigin('src:nav-a', kind: SourceKind.subsonic);
      const originB = CloudOrigin('src:nav-b', kind: SourceKind.subsonic);
      final h = await Harness.create(
        tracks: 0,
        remote: port,
        prepare: (h) async {
          final srcA = await addSource(
            h.db,
            kind: SourceKind.subsonic,
            uid: originA.sourceUid,
            name: 'Navidrome',
            root: 'https://nav-a.example',
          );
          await addMount(h.db, srcA, root: 'https://nav-a.example');
          final srcB = await addSource(
            h.db,
            kind: SourceKind.subsonic,
            uid: originB.sourceUid,
            name: 'Navidrome',
            root: 'https://nav-b.example',
          );
          await addMount(h.db, srcB, root: 'https://nav-b.example');
          final localSrc = await addSource(h.db);
          await addMount(h.db, localSrc, root: '/music-local');

          subA0 = TrackId(
            await addTrack(
              h.db,
              srcA,
              locator: 'a-0',
              title: 'First Gone',
              status: TrackStatus.remote,
            ),
          );
          localMissing = TrackId(
            await addTrack(
              h.db,
              localSrc,
              locator: 'local-gone.mp3',
              title: 'Local Missing',
              status: TrackStatus.missing,
            ),
          );
          subA1 = TrackId(
            await addTrack(
              h.db,
              srcA,
              locator: 'a-1',
              title: 'Account A Gone',
              status: TrackStatus.remote,
            ),
          );
          subB0 = TrackId(
            await addTrack(
              h.db,
              srcB,
              locator: 'b-0',
              title: 'Account B Gone',
              status: TrackStatus.remote,
            ),
          );
          playable = TrackId(
            await addTrack(
              h.db,
              srcA,
              locator: 'ok',
              title: 'Playable',
              status: TrackStatus.remote,
            ),
          );
          port.names[originA] = 'Navidrome';
          port.names[originB] = 'Navidrome';
          port.failures[port.uriFor(originA, 'a-0')] = const RemoteFailure(
            RemoteFailureKind.track,
            origin: originA,
            sourceName: 'Navidrome',
            cause: RemoteFailureCause.gone,
            code: 'gone',
          );
          port.failures[port.uriFor(originA, 'a-1')] = const RemoteFailure(
            RemoteFailureKind.track,
            origin: originA,
            sourceName: 'Navidrome',
            cause: RemoteFailureCause.gone,
            code: 'gone',
          );
          port.failures[port.uriFor(originB, 'b-0')] = const RemoteFailure(
            RemoteFailureKind.track,
            origin: originB,
            sourceName: 'Navidrome',
            cause: RemoteFailureCause.gone,
            code: 'gone',
          );
        },
      );
      addTearDown(h.close);

      // 1. Account A gone + local missing -> neutral TrackSkipped, never blames Navidrome.
      await h.c.playTracksForTool([
        subA0,
        localMissing,
        playable,
      ], contextLabel: 'test');
      await _settle(h);
      h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
      await _settle(h);
      expect(h.notices.last, isA<TrackSkipped>());
      final localMixed = h.notices.last as TrackSkipped;
      expect(localMixed.title, 'First Gone');
      expect(localMixed.reason, UnplayableReason.missing);
      expect(localMixed.count, 2);

      // 2. Account A gone + Account B gone (even with identical display name
      //    'Navidrome') -> neutral TrackSkipped, keeping the first title.
      h.notices.clear();
      await h.c.playTracksForTool([
        subA1,
        subB0,
        playable,
      ], contextLabel: 'test');
      await _settle(h);
      h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
      await _settle(h);
      h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
      await _settle(h);
      expect(h.notices.last, isA<TrackSkipped>());
      final crossAccount = h.notices.last as TrackSkipped;
      expect(crossAccount.title, 'Account A Gone');
      expect(crossAccount.reason, UnplayableReason.missing);
      expect(crossAccount.count, 2);
    });

    test('paired handed-next gone failure followed by already-gone track counts each entry once', () async {
      final port = _CloudPort();
      late TrackId t0, t1, t2, t3;
      const originA = CloudOrigin('src:nav-once', kind: SourceKind.subsonic);
      final h = await Harness.create(
        tracks: 0,
        remote: port,
        prepare: (h) async {
          final srcId = await addSource(
            h.db,
            kind: SourceKind.subsonic,
            uid: originA.sourceUid,
            name: 'Navidrome',
            root: 'https://nav-once.example',
          );
          await addMount(h.db, srcId, root: 'https://nav-once.example');
          t0 = TrackId(
            await addTrack(
              h.db,
              srcId,
              locator: 's0',
              title: 'One',
              status: TrackStatus.remote,
            ),
          );
          t1 = TrackId(
            await addTrack(
              h.db,
              srcId,
              locator: 's1',
              title: 'Two',
              status: TrackStatus.remote,
            ),
          );
          t2 = TrackId(
            await addTrack(
              h.db,
              srcId,
              locator: 's2',
              title: 'Three',
              status: TrackStatus.remote,
            ),
          );
          t3 = TrackId(
            await addTrack(
              h.db,
              srcId,
              locator: 's3',
              title: 'Four',
              status: TrackStatus.remote,
            ),
          );
          await (h.db.update(h.db.tracks)..where((t) => t.id.equals(t2.value)))
              .write(const TracksCompanion(scanError: Value('cloud_gone')));
          port.names[originA] = 'Navidrome';
          for (final loc in ['s0', 's1']) {
            port.failures[port.uriFor(originA, loc)] = const RemoteFailure(
              RemoteFailureKind.track,
              origin: originA,
              sourceName: 'Navidrome',
              cause: RemoteFailureCause.gone,
              code: 'gone',
            );
          }
        },
      );
      addTearDown(h.close);

      await h.c.playTracksForTool([t0, t1, t2, t3], contextLabel: 'test');
      await _settle(h);
      final loaded = h.loadedToken;
      final handedNext = h.engine.nexts.last!.token;
      // Emit both the loaded failure and the paired handed-next failure from
      // the same generation before reconcile runs on entry 1.
      h.engine.emit(EngineFailed(loaded, 'open failed'));
      h.engine.emit(EngineFailed(handedNext, 'open failed'));
      await _settle(h);

      final last = h.notices.whereType<TrackFailed>().last;
      expect(last.title, 'One');
      expect(last.sourceName, 'Navidrome');
      expect(last.cause, RemoteFailureCause.gone);
      expect(last.count, 3);
      expect(h.c.queueState.current, 3);
    });

    test('a load that opens in between resets the count', () async {
      final port = FakeRemotePlayback()
        ..fallback = _failure(RemoteFailureKind.track, code: '500');
      final h = await _make(port, remote: 8);
      await h.playUnasked();
      await _settle(h);

      Future<void> failLoaded() async {
        h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
        await _settle(h);
      }

      await failLoaded(); // 1
      await failLoaded(); // 2
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 90)));
      await _settle(h);
      await failLoaded(); // 1 again
      await failLoaded(); // 2 again
      expect(h.notices.whereType<PausedSourceBusy>(), isEmpty);
      expect(h.notices.whereType<TrackFailed>(), hasLength(4));
      expect(h.c.intent, PlayIntent.playing);
    });

    test(
      'engine code options-not-applied with no record: track path',
      () async {
        final port = FakeRemotePlayback();
        final h = await _make(port, remote: 3);
        await h.playUnasked();
        await _settle(h);
        h.engine.emit(
          EngineFailed(
            h.loadedToken,
            'open failed',
            code: 'options-not-applied',
          ),
        );
        await _settle(h);
        final failed = h.notices.single as TrackFailed;
        expect(failed.code, 'options-not-applied');
        expect(failed.cause, RemoteFailureCause.other);
        expect(h.c.queueState.current, 1);
        expect(h.engine.remoteLoads, 2);
      },
    );
  });

  group('source-level failures', () {
    test('options-timeout pauses as busy', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 3);
      await h.play();
      await _settle(h);
      h.engine.emit(
        EngineFailed(h.loadedToken, 'open failed', code: 'options-timeout'),
      );
      await _settle(h);
      expect(h.notices.single, isA<PausedSourceBusy>());
      expect(h.c.queueState.current, 0);
      expect(h.engine.remoteLoads, 1);
    });

    test('auth required pauses on the first failure', () async {
      final port = FakeRemotePlayback()
        ..fallback = _failure(RemoteFailureKind.authRequired);
      final h = await _make(port, remote: 3);
      h.engine.failEveryRemoteLoad = true;
      await h.play();
      await _settle(h);
      final n = h.notices.single as PausedNeedsConfig;
      expect(n.installId, 'inst-1');
      expect(n.sourceName, 'Zing');
      expect(h.c.queueState.current, 0);
      expect(h.engine.remoteLoads, 1);
    });

    test('failureOf that never answers is cut by the timer', () async {
      final port = FakeRemotePlayback()..failureNever = true;
      final h = await _make(port, remote: 3);
      await h.play();
      await _settle(h);
      h.engine.emit(
        EngineFailed(h.loadedToken, 'open failed', code: 'options-timeout'),
      );
      // The chain waits on the port: do not settle until the timer fires.
      await pumpEventQueue();
      expect(h.notices, isEmpty, reason: 'still waiting for the port');
      expect(h.failureTicker.active, 1);

      h.failureTicker.fire();
      await _settle(h);
      final busy = h.notices.single as PausedSourceBusy;
      expect(busy.sourceName, 'Zing', reason: 'the entry carries its name');
      expect(h.engine.remoteLoads, 1);
      expect(h.failureTicker.active, 0);
    });

    test('failed and advanced in one update: the advance is dropped', () async {
      for (final nextFails in [false, true]) {
        for (final remoteNext in [false, true]) {
          final port = FakeRemotePlayback();
          final h = await _make(
            port,
            remote: remoteNext ? 2 : 1,
            locals: remoteNext ? 0 : 1,
          );
          port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.offline);
          final ends = <TrackEnd>[];
          h.c.trackEnds.listen(ends.add);
          await h.play();
          await _settle(h);
          final cur = h.engine.loads.single.token;
          final next = h.engine.nexts.last!.token;
          final stopsBefore = h.engine.commands
              .where((c) => c == 'stop')
              .length;

          h.engine.emitFailedThenAdvanced(cur, next, nextFails: nextFails);
          await _settle(h);

          final label = 'nextFails=$nextFails remoteNext=$remoteNext';
          expect(h.c.queueState.current, 0, reason: label);
          expect(h.notices, hasLength(1), reason: label);
          expect(h.notices.single, isA<PausedOffline>(), reason: label);
          expect(ends, isEmpty, reason: label);
          expect(
            h.engine.commands.where((c) => c == 'stop').length,
            stopsBefore + 1,
            reason: label,
          );
          expect(h.c.intent, PlayIntent.paused, reason: label);
        }
      }
    });
  });

  group('block rule', () {
    test('automatic arrival at a blocked entry: one notice, no load', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 1, locals: 1);
      final remote = h.tracks[0];
      final local = h.tracks[1];
      port.failures[h.remoteUri(0)] = _failure(
        RemoteFailureKind.rateLimited,
        until: DateTime.fromMillisecondsSinceEpoch(h.now + 900000),
        pauseLength: const Duration(minutes: 15),
      );
      h.engine.failEveryRemoteLoad = true;
      await h.c.playTracks([remote], context: ctx);
      await _settle(h);
      expect(h.notices.single, isA<PausedRateLimited>());
      h.engine.failEveryRemoteLoad = false;

      // [local, remote]: the remote next of a paused install is not handed.
      await h.c.playTracks([local, remote], context: ctx);
      await _settle(h);
      expect(h.engine.loads.last.remote, isFalse);
      expect(h.engine.nexts.last, isNull);
      expect(h.notices, hasLength(1));

      final loaded = h.loadedToken;
      h.engine.emit(EngineLoaded(loaded, const Duration(seconds: 100)));
      h.engine.emit(EngineEnded(loaded));
      await _settle(h);

      expect(h.c.queueState.current, 1);
      expect(h.c.intent, PlayIntent.paused);
      expect(h.notices, hasLength(2));
      expect(h.notices.last, isA<PausedRateLimited>());
      expect(h.engine.remoteLoads, 1);

      // A drain on the same entry says nothing.
      await h.c.pause();
      await _settle(h);
      expect(h.notices, hasLength(2));
      expect(h.engine.remoteLoads, 1);
    });
  });

  group('removal in a mixed queue', () {
    test('R0 ends, R1 is gone: grouped skip, then the local entry', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 2, locals: 2);
      await h.play();
      await _settle(h);
      final first = h.engine.loads.single.token;
      h.engine.emit(EngineLoaded(first, const Duration(seconds: 200)));
      await _settle(h);

      // The plugin goes away while R0 plays; its next was never appended.
      port.removed.add('inst-1');
      h.engine.emit(EngineEnded(first));
      await _settle(h);

      final skipped = h.notices.single as TrackSkipped;
      expect(skipped.title, 'Blinding Lights');
      expect(skipped.reason, UnplayableReason.sourceRemoved);
      expect(skipped.count, 1);
      expect(h.engine.remoteLoads, 1);
      expect(h.engine.loads.last.path, '/music/t0.mp3');
      expect(h.notices.whereType<TrackFailed>(), isEmpty);
    });

    test('failed and handed next both gone: one skip for both', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 2, locals: 1);
      await h.playUnasked();
      await _settle(h);
      final cur = h.engine.loads.single.token;
      final next = h.engine.nexts.last!.token;
      port.removed.add('inst-1');
      port.fallback = _failure(RemoteFailureKind.sourceRemoved);

      h.engine.emitFailedThenAdvanced(cur, next, nextFails: true);
      await _settle(h);

      final skipped = h.notices.single as TrackSkipped;
      expect(skipped.title, 'Shape of You');
      expect(skipped.count, 2);
      expect(h.notices.whereType<TrackFailed>(), isEmpty);
      expect(h.engine.loads.last.path, '/music/t0.mp3');
    });
    test('handed next fails as removed while the current plays: it is current '
        'and skipped with one notice', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 2, locals: 1);
      await h.play();
      await _settle(h);
      final first = h.engine.loads.single.token;
      final handed = h.engine.nexts.last!.token;
      h.engine.emit(EngineLoaded(first, const Duration(seconds: 200)));
      await _settle(h);

      port.removed.add('inst-1');
      port.failures[h.remoteUri(1)] = _failure(RemoteFailureKind.sourceRemoved);
      h.engine.emit(EngineFailed(handed, 'open failed'));
      await _settle(h);

      final skipped = h.notices.single as TrackSkipped;
      expect(skipped.title, 'Blinding Lights');
      expect(skipped.reason, UnplayableReason.sourceRemoved);
      expect(h.notices.whereType<TrackFailed>(), isEmpty);
      expect(h.engine.loads.last.path, '/music/t0.mp3');
      expect(h.engine.loads.last.remote, isFalse);
      expect(h.c.queueState.current, 2);
    });
  });

  group('short remote queues', () {
    test('every track failing stops after one notice each', () async {
      final port = FakeRemotePlayback()
        ..fallback = _failure(RemoteFailureKind.track, code: '500');
      final h = await _make(port, remote: 2);
      h.engine.failEveryRemoteLoad = true;
      await h.playUnasked();
      await _settle(h);

      expect(h.notices, hasLength(2));
      expect(h.notices.first, isA<TrackFailed>());
      expect(h.notices.last, isA<StoppedAtFailure>());
      expect(h.c.intent, PlayIntent.paused);
      expect(h.engine.remoteLoads, 1);
    });

    test('paired track failure followed by a rate-limited handed next pauses without reloading', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 2);
      port.failures[h.remoteUri(0)] = _failure(
        RemoteFailureKind.track,
        code: '500',
      );
      port.failures[h.remoteUri(1)] = _failure(
        RemoteFailureKind.rateLimited,
        until: DateTime.fromMillisecondsSinceEpoch(h.now + 60000),
        pauseLength: const Duration(seconds: 60),
      );
      final gate = Completer<void>();
      h.engine.loadGate = gate.future;
      await h.playUnasked();
      await pumpEventQueue();
      final first = h.engine.loads.single.token;
      final second = h.engine.nexts.last!.token;
      h.engine.emit(EngineFailed(first, 'open failed'));
      h.engine.emit(EngineFailed(second, 'open failed'));
      await pumpEventQueue();
      h.engine.loadGate = null;
      gate.complete();
      await _settle(h);

      expect(h.notices, [isA<TrackFailed>(), isA<PausedRateLimited>()]);
      expect(h.c.intent, PlayIntent.paused);
      expect(h.c.queueState.current, 1);
      expect(h.engine.remoteLoads, 1);
      expect(port.failureCalls, 2);
    });
  });

  group('rate limit edges', () {
    test('an end in the past is a pause that is already over', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 2);
      port.failures[h.remoteUri(0)] = _failure(
        RemoteFailureKind.rateLimited,
        until: DateTime.fromMillisecondsSinceEpoch(h.now - 5000),
      );
      h.engine.failEveryRemoteLoad = true;
      await h.play();
      await _settle(h);
      final n = h.notices.single as PausedRateLimited;
      expect(n.remaining, Duration.zero);
      expect(n.pauseLength, Duration.zero);
      expect(h.c.intent, PlayIntent.paused);

      h.engine.failEveryRemoteLoad = false;
      await h.c.play();
      await _settle(h);
      expect(h.engine.remoteLoads, 2, reason: 'not blocked any more');
    });

    test('the end never exceeds the announced pause length', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 2);
      port.failures[h.remoteUri(0)] = _failure(
        RemoteFailureKind.rateLimited,
        until: DateTime.fromMillisecondsSinceEpoch(h.now + 3600000),
        pauseLength: const Duration(minutes: 5),
      );
      h.engine.failEveryRemoteLoad = true;
      await h.play();
      await _settle(h);
      expect(
        (h.notices.single as PausedRateLimited).remaining,
        const Duration(minutes: 5),
      );
    });
  });

  group('lifting', () {
    for (final kind in [
      RemoteFailureKind.busy,
      RemoteFailureKind.needsConfig,
    ]) {
      group(kind.name, () {
        Future<Harness> paused() async {
          final port = FakeRemotePlayback()..fallback = _failure(kind);
          final h = await _make(port, remote: 4);
          h.engine.failEveryRemoteLoad = true;
          await h.c.playTracks(h.tracks, startIndex: 1, context: ctx);
          await _settle(h);
          expect(h.notices, hasLength(1));
          return h;
        }

        test('next moves on without a new notice', () async {
          final h = await paused();
          await h.c.next();
          await _settle(h);
          expect(h.c.queueState.current, 2);
          expect(h.notices, hasLength(1));
          expect(h.engine.remoteLoads, 1);
        });

        test('previous moves on without a new notice', () async {
          final h = await paused();
          await h.c.previous();
          await _settle(h);
          expect(h.c.queueState.current, 0);
          expect(h.notices, hasLength(1));
          expect(h.engine.remoteLoads, 1);
        });

        test('playEntry opens that entry once', () async {
          final h = await paused();
          await h.c.playEntry(h.c.queueState.items[3].entryId);
          await _settle(h);
          expect(h.engine.remoteLoads, 2);
          expect(h.engine.loads.last.token.entryId, 4);
        });

        test('a new queue opens its first entry once', () async {
          final h = await paused();
          await h.c.playTracks(h.tracks, context: ctx);
          await _settle(h);
          expect(h.engine.remoteLoads, 2);
        });
      });
    }
  });

  group('focus denied', () {
    test('a remote current is not opened', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 2);
      h.focus.grant = false;
      await h.play();
      await _settle(h);
      expect(h.notices.single, isA<FocusDenied>());
      expect(h.engine.remoteLoads, 0);
      expect(h.c.intent, PlayIntent.paused);

      h.focus.grant = true;
      await h.c.play();
      await _settle(h);
      expect(h.engine.remoteLoads, 1);
    });

    test('a remote next is not handed over', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 1, locals: 1);
      await h.c.playTracks([h.tracks[1], h.tracks[0]], context: ctx);
      await _settle(h);
      expect(h.engine.remoteNexts, 1);
      await h.c.pause();
      await _settle(h);
      // The next already handed over stays handed across the pause.
      expect(h.engine.nexts.last, isNotNull);
      expect(h.engine.remoteNexts, 1);

      h.focus.grant = false;
      await h.c.play();
      await _settle(h);
      expect(h.engine.remoteNexts, 1, reason: 'no hand-over without focus');
      expect(h.engine.nexts.last, isNull);
      expect(h.notices.last, isA<FocusDenied>());
    });
  });

  group('handed next across a pause', () {
    test('stays handed on pause and resume: no new hand-over', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 3);
      await h.play();
      await _settle(h);
      final handed = h.engine.nexts.last!.token;
      final calls = h.engine.nexts.length;

      await h.c.pause();
      await _settle(h);
      expect(h.engine.nexts, hasLength(calls));
      await h.c.play();
      await _settle(h);
      expect(h.engine.nexts, hasLength(calls));
      expect(h.engine.nexts.last!.token, handed);
      expect(port.openOptionsCalls, lessThanOrEqualTo(2));
    });

    test('a next not handed yet is not handed while paused', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 2, locals: 2);
      await h.c.playTracks([h.tracks[2], h.tracks[3]], context: ctx);
      await _settle(h);
      await h.c.pause();
      await _settle(h);

      // A remote entry queued next while paused is not handed over.
      await h.c.playNext([h.tracks[0]]);
      await _settle(h);
      expect(h.engine.remoteNexts, 0);
      expect(h.engine.nexts.last, isNull);
    });

    test('a queue edit that changes the next while paused drops it', () async {
      final port = FakeRemotePlayback();
      final h = await _make(port, remote: 3);
      await h.play();
      await _settle(h);
      await h.c.pause();
      await _settle(h);
      final queue = h.c.queueState;
      // Remove the handed next (entry after the current): the one behind it
      // is a new remote next and is not handed during the pause.
      await h.c.remove({queue.items[1].entryId});
      await _settle(h);
      expect(h.engine.nexts.last, isNull);
    });
  });

  test(
    'a remote failure queued behind a task at dispose is not a track failure',
    () async {
      final port = FakeRemotePlayback()
        ..fallback = _failure(RemoteFailureKind.busy);
      final h = await _make(port, remote: 2);
      await h.play();
      await _settle(h);
      // Hold the chain on a pause, queue the failure behind it, then dispose.
      final gate = Completer<void>();
      h.engine.pauseGate = gate.future;
      unawaited(h.c.pause());
      await pumpEventQueue();
      h.engine.emit(EngineFailed(h.loadedToken, 'open failed'));
      await pumpEventQueue();
      final disposed = h.c.dispose();
      gate.complete();
      await disposed;
      expect(h.notices.whereType<TrackFailed>(), isEmpty);
    },
  );

  test('retry after dispose does nothing and throws nothing', () async {
    final port = FakeRemotePlayback()
      ..fallback = _failure(RemoteFailureKind.busy);
    final h = await _make(port, remote: 2);
    h.engine.failEveryRemoteLoad = true;
    await h.play();
    await _settle(h);
    final retry = (h.notices.single as PausedSourceBusy).retry;
    await h.c.dispose();

    final errors = <Object>[];
    await runZonedGuarded(() async {
      retry();
      await pumpEventQueue();
    }, (e, _) => errors.add(e));
    expect(errors, isEmpty);
    expect(h.engine.remoteLoads, 1);
  });
}

class _CloudPort extends NoRemotePlayback {
  final names = <RemoteOrigin, String>{};
  final failures = <Uri, RemoteFailure?>{};

  Uri uriFor(CloudOrigin origin, String locator) => Uri.parse(
    'http://127.0.0.1:1/tok/source-cloud/${origin.sourceUid}/${Uri.encodeComponent(locator)}',
  );

  @override
  Future<Playable> urlFor(RemoteTrackRef ref) async {
    final origin = ref.origin as CloudOrigin;
    return RemoteStream(
      uriFor(origin, ref.locator),
      ref.durationMs,
      origin: origin,
      sourceName: names[origin] ?? 'Cloud',
    );
  }

  @override
  Future<RemoteFailure?> failureOf(Uri uri) async => failures[uri];
}
