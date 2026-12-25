import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/playback/domain/repeat_mode.dart';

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

  test('passing over does not count to the stop after failures', () async {
    final w = await _make(remote: 5);
    final t = w.h.tracks;
    await _start(w.h, [t[5], t[0], t[1], t[2], t[3], t[4], t[6]]);
    await _nextFailsOffline(w.h, w.port);

    expect(_current(w.h), 6);
    expect(w.h.notices.whereType<StoppedAtFailure>(), isEmpty);
  });
}
