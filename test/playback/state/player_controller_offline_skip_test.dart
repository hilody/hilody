import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/library_keys.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/media/domain/track_info.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';
import 'package:hilody/src/playback/domain/sleep_policies.dart';
import 'package:hilody/src/playback/state/album_key_cache.dart';

import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

const _offline = RemoteFailure(
  RemoteFailureKind.offline,
  installId: 'inst-1',
  sourceName: 'Cloud',
);

/// [remote] streams `R0..` followed by [local] files on the device.
Future<({Harness h, FakeRemotePlayback port})> _make({
  int remote = 4,
  int local = 2,
}) async {
  final port = FakeRemotePlayback();
  final h = await Harness.create(
    tracks: local,
    remoteTracks: remote,
    remote: port,
  );
  addTearDown(h.close);
  return (h: h, port: port);
}

Future<void> _settle(Harness h) async {
  await h.settle();
  await h.settle();
}

/// Plays [ids] from the first, which opens; the network is up.
Future<void> _start(Harness h, List<TrackId> ids) async {
  await h.c.playTracks(ids, startIndex: 0, context: ctx);
  await _settle(h);
  await _opens(h);
}

Future<void> _opens(Harness h) async {
  h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
  await _settle(h);
}

/// The current song ends, the engine takes the handed next and that one
/// fails for want of a network.
Future<void> _nextFailsOffline(Harness h, FakeRemotePlayback port) async {
  port.fallback = _offline;
  final next = h.engine.nexts.last!.token;
  h.engine.emit(EngineAdvanced(next));
  await _settle(h);
  h.engine.emit(EngineFailed(next, 'gone'));
  await _settle(h);
}

int _current(Harness h) => h.c.queueState.current!;

/// The current song ends and the next one, a stream, opens: nobody chose it.
Future<EngineToken> _advances(Harness h) async {
  final next = h.engine.nexts.last!.token;
  h.engine.emit(EngineAdvanced(next));
  h.engine.emit(EngineLoaded(next, const Duration(seconds: 200)));
  await _settle(h);
  return next;
}

/// The song in the engine fails for want of a network: [token] after the
/// engine moved on by itself, else the last load.
Future<void> _failsOffline(
  Harness h,
  FakeRemotePlayback port, [
  EngineToken? token,
]) async {
  port.fallback = _offline;
  h.engine.emit(EngineFailed(token ?? h.loadedToken, 'gone'));
  await _settle(h);
}

void main() {
  test('passes over the streams to the next file, with one notice', () async {
    final w = await _make();
    final t = w.h.tracks;
    // File, stream, stream, stream, file.
    await _start(w.h, [t[4], t[0], t[1], t[2], t[5]]);
    await _nextFailsOffline(w.h, w.port);

    expect(_current(w.h), 4);
    expect(w.h.c.intent, PlayIntent.playing);
    expect(w.h.engine.loads.last.remote, isFalse);
    final skipped = w.h.notices.single as TrackSkipped;
    expect(skipped.reason, UnplayableReason.offline);
    expect(skipped.count, 3);
  });

  test('no file after it: stops there with the offline notice', () async {
    final w = await _make();
    final t = w.h.tracks;
    await _start(w.h, [t[4], t[0], t[1]]);
    await _nextFailsOffline(w.h, w.port);

    expect(_current(w.h), 1);
    expect(w.h.c.intent, PlayIntent.paused);
    expect(w.h.notices.single, isA<PausedOffline>());
  });

  test('repeat all with nothing playable does not go round', () async {
    final w = await _make(local: 0);
    await w.h.c.setRepeat(RepeatMode.all);
    await _start(w.h, w.h.tracks);
    // Only the second song has lost the network: the fake's answer for the
    // first one would read as a cut of it.
    w.port.failures[w.h.remoteUri(1)] = _offline;
    final next = w.h.engine.nexts.last!.token;
    w.h.engine.emit(EngineAdvanced(next));
    await _settle(w.h);
    w.h.engine.emit(EngineFailed(next, 'gone'));
    await _settle(w.h);
    final loads = w.h.engine.loads.length;
    await _settle(w.h);

    expect(_current(w.h), 1);
    expect(w.h.c.intent, PlayIntent.paused);
    expect(w.h.engine.loads, hasLength(loads));
    expect(w.h.notices.single, isA<PausedOffline>());
  });

  test('repeat all wraps to the file in front', () async {
    final w = await _make();
    final t = w.h.tracks;
    await w.h.c.setRepeat(RepeatMode.all);
    await _start(w.h, [t[4], t[0], t[1]]);
    await _nextFailsOffline(w.h, w.port);

    expect(_current(w.h), 0);
    expect(w.h.c.intent, PlayIntent.playing);
  });

  test('a song the user picked stays, with the offline notice', () async {
    final w = await _make();
    final t = w.h.tracks;
    await _start(w.h, [t[4], t[0], t[5]]);
    w.port.fallback = _offline;
    await w.h.c.playEntry(w.h.c.queueState.items[1].entryId);
    await _settle(w.h);
    w.h.engine.emit(EngineFailed(w.h.loadedToken, 'gone'));
    await _settle(w.h);

    expect(_current(w.h), 1);
    expect(w.h.c.intent, PlayIntent.paused);
    expect(w.h.notices.single, isA<PausedOffline>());
  });

  test('Next onto a stream passes on to the file', () async {
    final w = await _make();
    final t = w.h.tracks;
    await _start(w.h, [t[4], t[0], t[5]]);
    w.port.fallback = _offline;
    await w.h.c.next();
    await _settle(w.h);
    w.h.engine.emit(EngineFailed(w.h.loadedToken, 'gone'));
    await _settle(w.h);

    expect(_current(w.h), 2);
    expect(w.h.c.intent, PlayIntent.playing);
  });

  test('shuffled: goes to the next file in play order', () async {
    final w = await _make(remote: 8);
    await w.h.c.playTracks(
      w.h.tracks,
      startIndex: 8,
      shuffle: true,
      context: ctx,
    );
    await _settle(w.h);
    await _opens(w.h);
    final items = w.h.c.queueState.items;
    final local = {w.h.tracks[8], w.h.tracks[9]};
    final file = items.indexWhere((i) => local.contains(i.trackId), 1);
    expect(file, greaterThan(1), reason: 'streams lie between the files');
    await _nextFailsOffline(w.h, w.port);

    expect(_current(w.h), file);
    expect((w.h.notices.single as TrackSkipped).count, file - 1);
  });

  test('a network that came back is used by the next stream', () async {
    final w = await _make();
    final t = w.h.tracks;
    await _start(w.h, [t[4], t[0], t[5], t[1]]);
    await _nextFailsOffline(w.h, w.port);
    w.port.fallback = null;
    await _opens(w.h);
    final next = w.h.engine.nexts.last!;
    expect(next.remote, isTrue);
    w.h.engine.emit(EngineAdvanced(next.token));
    w.h.engine.emit(EngineLoaded(next.token, const Duration(seconds: 200)));
    await _settle(w.h);

    expect(_current(w.h), 3);
    expect(w.h.c.intent, PlayIntent.playing);
  });

  test('a seek holds the song in place without a network', () async {
    final w = await _make();
    final t = w.h.tracks;
    await _start(w.h, [t[4], t[0], t[5]]);
    final next = w.h.engine.nexts.last!.token;
    w.h.engine.emit(EngineAdvanced(next));
    w.h.engine.emit(EngineLoaded(next, const Duration(seconds: 200)));
    await _settle(w.h);
    w.port.fallback = _offline;
    await w.h.c.seek(const Duration(seconds: 100));
    w.h.engine.emit(EngineFailed(next, 'gone'));
    await _settle(w.h);

    expect(_current(w.h), 1);
    expect(w.h.c.intent, PlayIntent.paused);
  });

  for (final (name, queue, policy) in [
    ('end of track', [4, 0, 5], (Harness h) => EndOfTrackPolicy()),
    ('end of queue', [4, 0], (Harness h) => EndOfQueuePolicy()),
    (
      'end of album',
      [4, 0, 1, 5],
      (Harness h) => EndOfAlbumPolicy(
        albumOf: (id) => AlbumKnown(
          AlbumKey('a', id == h.tracks[0] || id == h.tracks[1] ? 'x' : 'y'),
        ),
        want: (_) {},
      ),
    ),
  ]) {
    test('the $name sleep stop is not passed, under repeat all', () async {
      final w = await _make();
      await w.h.c.setRepeat(RepeatMode.all);
      await _start(w.h, [for (final i in queue) w.h.tracks[i]]);
      final playing = await _advances(w.h);
      await w.h.c.setSleepStopPolicy(policy(w.h));
      await _settle(w.h);
      await _failsOffline(w.h, w.port, playing);

      expect(_current(w.h), 1);
      expect(w.h.c.intent, PlayIntent.paused);
    });
  }

  test('the end of album stop passes a long run of streams whose albums '
      'load late', () async {
    final w = await _make(remote: 4);
    final t = w.h.tracks;
    // The database answers only when the test says, never during the skip.
    final pending = <void Function()>[];
    final keys = AlbumKeyCache(
      loaded: () => const {},
      load: (ids) {
        final answer = Completer<List<TrackInfo>>();
        pending.add(
          () => answer.complete([
            for (final id in ids)
              TrackInfo(
                id: id,
                title: 'T',
                status: TrackAvailability.present,
                relPath: 't.flac',
                albumKey: AlbumKey('a', 'x'),
              ),
          ]),
        );
        return answer.future;
      },
      // As the sleep timer does: the player decides again.
      onAnswer: () => unawaited(w.h.c.sleepPolicyChanged()),
    );
    addTearDown(keys.dispose);
    await _start(w.h, [t[4], t[0], t[1], t[2], t[3], t[5]]);
    await w.h.c.setSleepStopPolicy(
      EndOfAlbumPolicy(albumOf: keys.lookup, want: keys.want),
    );
    await _settle(w.h);
    for (final answer in pending) {
      answer();
    }
    pending.clear();
    await _settle(w.h);
    await _nextFailsOffline(w.h, w.port);

    expect(_current(w.h), 5);
    expect(w.h.c.intent, PlayIntent.playing);
  });

  for (final (name, startIndex, shuffle, passes) in [
    ('Play all', null, false, true),
    ('shuffle play', 0, true, true),
    ('a tap on the first row', 0, false, false),
  ]) {
    test('$name, the first stream without a network', () async {
      final w = await _make();
      final t = w.h.tracks;
      await w.h.c.playTracks(
        [t[0], t[4]],
        startIndex: startIndex,
        shuffle: shuffle,
        context: ctx,
      );
      await _settle(w.h);
      await _failsOffline(w.h, w.port);

      expect(_current(w.h), passes ? 1 : 0);
      expect(w.h.c.intent, passes ? PlayIntent.playing : PlayIntent.paused);
    });
  }

  test('Play after a pause does not choose the song', () async {
    final w = await _make();
    final t = w.h.tracks;
    await _start(w.h, [t[4], t[0], t[5]]);
    final playing = await _advances(w.h);
    await w.h.c.pause();
    await w.h.c.play();
    await _settle(w.h);
    await _failsOffline(w.h, w.port, playing);

    expect(_current(w.h), 2);
  });

  test('Play on a song that never opened chooses it', () async {
    final w = await _make();
    final t = w.h.tracks;
    await w.h.c.playTracks([t[0], t[4]], context: ctx);
    await _settle(w.h);
    await w.h.c.pause();
    await w.h.c.play();
    await _settle(w.h);
    await _failsOffline(w.h, w.port);

    expect(_current(w.h), 0);
    expect(w.h.c.intent, PlayIntent.paused);
  });

  test('a tapped song that opened and then drops passes on', () async {
    final w = await _make();
    final t = w.h.tracks;
    await w.h.c.playTracks([t[4], t[0], t[5]], startIndex: 1, context: ctx);
    await _settle(w.h);
    await _opens(w.h);
    await _failsOffline(w.h, w.port);

    expect(_current(w.h), 2);
    expect(w.h.c.intent, PlayIntent.playing);
  });

  test('Play starting a finished queue over chooses no song', () async {
    final w = await _make();
    final t = w.h.tracks;
    await _start(w.h, [t[0], t[4]]);
    final last = await _advances(w.h);
    w.h.engine.emit(EngineEnded(last));
    await _settle(w.h);
    expect(w.h.c.intent, PlayIntent.paused);
    await w.h.c.play();
    await _settle(w.h);
    await _failsOffline(w.h, w.port);

    expect(_current(w.h), 1);
    expect(w.h.c.intent, PlayIntent.playing);
  });

  test('repeat one stays on the song', () async {
    final w = await _make();
    final t = w.h.tracks;
    await _start(w.h, [t[4], t[0], t[5]]);
    final playing = await _advances(w.h);
    await w.h.c.setRepeat(RepeatMode.one);
    await _settle(w.h);
    await _failsOffline(w.h, w.port, playing);

    expect(_current(w.h), 1);
    expect(w.h.c.intent, PlayIntent.paused);
  });

  test('a counted repeat stays on the song', () async {
    final w = await _make();
    final t = w.h.tracks;
    await _start(w.h, [t[4], t[0], t[5]]);
    final playing = await _advances(w.h);
    await w.h.c.setRepeatTimes(5);
    await _settle(w.h);
    await _failsOffline(w.h, w.port, playing);

    expect(_current(w.h), 1);
    expect(w.h.c.intent, PlayIntent.paused);
  });

  test('a file that already failed is not passed on to', () async {
    final w = await _make();
    final t = w.h.tracks;
    await w.h.c.setRepeat(RepeatMode.all);
    await _start(w.h, [t[4], t[0]]);
    w.h.engine.emit(EngineFailed(w.h.loadedToken, 'bad file'));
    await _settle(w.h);
    await _failsOffline(w.h, w.port);

    expect(_current(w.h), 1);
    expect(w.h.c.intent, PlayIntent.paused);
  });

  for (final (ahead, found) in [(499, true), (500, false)]) {
    test('a file $ahead entries ahead: found $found', () async {
      final w = await _make();
      final t = w.h.tracks;
      await _start(w.h, [t[4], for (var i = 0; i < ahead; i++) t[0], t[5]]);
      await _nextFailsOffline(w.h, w.port);

      expect(_current(w.h), found ? ahead + 1 : 1);
    });
  }

  test('passing over does not count to the stop after failures', () async {
    final w = await _make(remote: 5);
    final t = w.h.tracks;
    await _start(w.h, [t[5], t[0], t[1], t[2], t[3], t[4], t[6]]);
    await _nextFailsOffline(w.h, w.port);

    expect(_current(w.h), 6);
    expect(w.h.notices.whereType<StoppedAtFailure>(), isEmpty);
  });
}
