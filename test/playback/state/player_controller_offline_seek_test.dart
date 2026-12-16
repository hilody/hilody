import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/playback_settings.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

Duration _s(int n) => Duration(seconds: n);

const _offline = RemoteFailure(
  RemoteFailureKind.offline,
  installId: 'inst-1',
  sourceName: 'Zing',
);

/// A resolver that can be held: a command that reads through it keeps the
/// chain busy.
class _HeldResolver implements PlayableResolver {
  _HeldResolver(this.inner);
  final PlayableResolver inner;
  Completer<void>? gate;

  @override
  Future<Map<TrackId, Playable>> resolve(List<TrackId> ids) async {
    await gate?.future;
    return inner.resolve(ids);
  }
}

/// A seek to a place that is not cached, while offline: mpv's request is cut
/// by the proxy after 40 s of silence and mpv goes on from its old read edge.
void main() {
  late FakeRemotePlayback port;
  late Harness h;

  Future<void> settle() async {
    await h.settle();
    await h.settle();
  }

  _HeldResolver? resolver;

  Future<void> start({int remote = 2, int local = 0}) async {
    port = FakeRemotePlayback();
    h = await Harness.create(
      tracks: local,
      remoteTracks: remote,
      remote: port,
      wrapResolver: (r) => resolver = _HeldResolver(r),
    );
    addTearDown(h.close);
    await h.play();
    await settle();
    h.engine.emit(EngineLoaded(h.loadedToken, _s(6347)));
    await settle();
    h.engine.tickPosition(_s(1));
    await h.c.seek(_s(1264));
    h.engine.tickPosition(_s(1264));
    await settle();
  }

  /// Plays a 6347 s stream at 1264 s, then seeks to [to] and stays silent 39 s.
  Future<void> seekOffline(int to) async {
    await start();
    await h.c.seek(_s(to));
    h.engine.tickPosition(_s(to)); // mpv reports the target while it seeks
    for (var i = 0; i < 39; i++) {
      h.now += 1000;
      await h.advanceStall(_s(1));
    }
    expect(h.notices, isEmpty);
    // The proxy cuts the body: a record, then mpv's seek fails.
    port.failures[h.remoteUri(0)] = _offline;
  }

  void pausedAt(int s) {
    expect(h.notices.single, isA<PausedOffline>());
    expect(h.c.intent, PlayIntent.paused);
    expect(h.settings.read(positionMsSetting.key), s * 1000);
  }

  Future<void> tickAt(int s) async {
    h.engine.tickPosition(_s(s));
    h.now += 1000;
    await h.advanceStall(_s(1));
  }

  test('back: mpv lands at its read edge and plays on', () async {
    await seekOffline(815);
    for (var t = 1660; t < 1675; t++) {
      await tickAt(t);
    }
    pausedAt(815);
  });

  test('forward: no tick, the stall check pauses', () async {
    await seekOffline(4977);
    for (var t = 0; t < 8; t++) {
      h.now += 1000;
      await h.advanceStall(_s(1));
    }
    pausedAt(4977);
  });

  test('a jump with no record is accepted', () async {
    await seekOffline(815);
    port.failures.clear();
    h.engine.tickPosition(_s(1660));
    await settle();
    h.engine.tickPosition(_s(1661));
    await settle();
    expect(h.notices, isEmpty);
    expect(h.c.intent, PlayIntent.playing);
    expect((await h.c.position.first).position, _s(1661));
  });

  test('a tick just past the target does not disarm the check', () async {
    await seekOffline(815);
    h.engine.tickPosition(_s(816));
    await settle();
    await tickAt(1660);
    await tickAt(1661);
    pausedAt(815);
  });

  test('a seek that landed and played ignores an old record', () async {
    await start();
    port.failures[h.remoteUri(0)] = _offline; // left by an earlier cut
    await h.c.seek(_s(815));
    h.engine.tickPosition(_s(815));
    await settle();
    await tickAt(818); // real play past the target
    await tickAt(900); // far later tick of the same load
    await tickAt(901);
    expect(h.notices, isEmpty);
    expect(h.c.intent, PlayIntent.playing);
  });

  test('the check does not outlive the file it was made on', () async {
    await start();
    await h.c.seek(_s(10)); // armed, never heard
    await h.c.next();
    await settle();
    h.engine.emit(EngineLoaded(h.loadedToken, _s(300)));
    await settle();
    port.failures[h.remoteUri(1)] = _offline;
    await tickAt(100);
    await tickAt(101);
    expect(h.notices, isEmpty);
    expect(h.c.intent, PlayIntent.playing);
  });

  test('a first tick 4 s past the target is play, not a jump', () async {
    await seekOffline(815);
    await tickAt(819);
    await tickAt(1660);
    await tickAt(1661);
    expect(h.notices, isEmpty);
    expect(h.c.intent, PlayIntent.playing);
  });

  test('a first tick 6 s past the target is a jump', () async {
    await seekOffline(815);
    await tickAt(821);
    await tickAt(822);
    pausedAt(815);
  });

  test('a track failure on a jump skips the entry like any cut', () async {
    await seekOffline(815);
    port.failures[h.remoteUri(0)] = const RemoteFailure(
      RemoteFailureKind.track,
      installId: 'inst-1',
      sourceName: 'Zing',
      code: 'http-403',
      cause: RemoteFailureCause.other,
    );
    await tickAt(1660);
    await tickAt(1661);
    expect(h.notices.single, isA<TrackFailed>());
    expect(h.c.queueState.current, 1);
  });

  test('a port that never answers lets ticks flow again', () async {
    await seekOffline(815);
    port.failureNever = true;
    h.engine.tickPosition(_s(1660));
    await pumpEventQueue();
    h.engine.tickPosition(_s(1661)); // held while the port is asked
    await pumpEventQueue();
    h.failureTicker.fire();
    await settle();
    await tickAt(1662);
    await tickAt(1663);
    expect(h.notices, isEmpty);
    expect(h.c.intent, PlayIntent.playing);
    expect((await h.c.position.first).position, _s(1663));
  });

  test('a seek queued before the check is not paused by it', () async {
    await seekOffline(815);
    final newer = h.c.seek(_s(300));
    h.engine.tickPosition(_s(1660));
    await newer;
    await settle();
    h.engine.tickPosition(_s(300));
    await settle();
    await tickAt(302);
    await tickAt(303);
    expect(h.notices, isEmpty);
    expect(h.c.intent, PlayIntent.playing);
    expect((await h.c.position.first).position, _s(303));
  });

  test('a local file keeps accepting any position after a seek', () async {
    port = FakeRemotePlayback();
    h = await Harness.create(tracks: 2, remote: port);
    addTearDown(h.close);
    await h.play();
    await settle();
    h.engine.emit(EngineLoaded(h.loadedToken, _s(6347)));
    await settle();
    h.engine.tickPosition(_s(1));
    await h.c.seek(_s(815));
    h.engine.tickPosition(_s(815));
    await settle();
    await tickAt(1660);
    await tickAt(1661);
    expect(h.notices, isEmpty);
    expect((await h.c.position.first).position, _s(1661));
  });

  /// A jump that arrives while another command holds the chain: the jumped
  /// position is neither shown nor saved, then the check pauses at the target.
  for (final landing in [1660, 6300]) {
    test(
      'a jump to $landing during a busy chain is not shown or saved',
      () async {
        await seekOffline(815);
        final shown = <Duration>[];
        final sub = h.c.position.listen((p) => shown.add(p.position));
        addTearDown(sub.cancel);
        resolver!.gate = Completer<void>();
        final busy = h.c.setShuffle(true);
        await pumpEventQueue();
        h.engine.tickPosition(_s(landing));
        await pumpEventQueue();
        h.engine.tickPosition(_s(landing + 1));
        await pumpEventQueue();
        expect(shown.where((p) => p >= _s(landing)), isEmpty);
        expect(h.settings.read(positionMsSetting.key), isNot(landing * 1000));
        expect(
          h.settings.read(positionMsSetting.key),
          isNot((landing + 1) * 1000),
        );
        resolver!.gate!.complete();
        await busy;
        await settle();
        pausedAt(815);
      },
    );
  }

  test('ticks are held while the stall check asks the port', () async {
    await start();
    await tickAt(1268); // real play: the seek is heard
    final shown = <Duration>[];
    final sub = h.c.position.listen((p) => shown.add(p.position));
    addTearDown(sub.cancel);
    await pumpEventQueue();
    shown.clear(); // the replay of the last value
    port.failureNever = true;
    h.stallMs += 6000;
    h.stallTicker.fire(); // the stall check now waits for the port
    await pumpEventQueue();
    h.engine.tickPosition(_s(1270));
    await pumpEventQueue();
    final during = List.of(shown);
    h.failureTicker.fire();
    await settle();
    expect(during, isEmpty, reason: 'a tick counted while the port was asked');
  });
}
