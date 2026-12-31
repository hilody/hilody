import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/online/data/playback/remote_playback_impl.dart';
import 'package:hilody/src/online/data/run/streaming_run_client.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:hilody/src/plugins/data/store/plugin_rows.dart';
import 'package:hilody/src/plugins/domain/run/run_outcome.dart';

import '../../lyrics/support/fake_plugin_runner.dart';
import '../../playback/support/controller_harness.dart';
import '../../playback/support/fake_audio_engine.dart';
import '../../plugins/data/store_test_support.dart' show testInstallId;
import '../tracks/tracks_test_support.dart';
import 'support/impl_rig.dart';
import 'support/proxy_net.dart';

/// Hands calls to a port that exists only after the harness has its tracks.
class _LatePort implements RemotePlayback {
  late RemotePlayback target;

  @override
  Future<Playable> urlFor(RemoteTrackRef ref) => target.urlFor(ref);

  @override
  Future<RemoteOpenOptions?> openOptionsFor(
    Uri uri, {
    required Future<void> abandoned,
  }) => target.openOptionsFor(uri, abandoned: abandoned);

  @override
  Future<RemoteFailure?> failureOf(Uri uri) => target.failureOf(uri);

  @override
  RemoteFailure? startLost(Uri uri) => target.startLost(uri);

  @override
  void prepare(Uri uri) => target.prepare(uri);

  @override
  bool dropCached(Uri uri) => target.dropCached(uri);
}

/// An engine that opens a remote entry through the port, as the real one
/// does, and reports a refusal the way mpv does: the entry fails, mpv moves
/// on to the next one, which is opened (and refused) the same way.
class _PortEngine extends FakeAudioEngine {
  _PortEngine(this.port);

  final RemotePlayback port;

  Future<bool> _opens(EngineMedia m) async =>
      await port.openOptionsFor(
        Uri.parse(m.uri),
        abandoned: Completer<void>().future,
      ) !=
      null;

  @override
  Future<void> load(
    EngineMedia current, {
    EngineMedia? next,
    required bool play,
    Duration start = Duration.zero,
  }) async {
    await super.load(current, next: next, play: play, start: start);
    if (!current.remote) return;
    if (await _opens(current)) {
      emit(EngineLoaded(current.token, const Duration(seconds: 100)));
      return;
    }
    emit(EngineFailed(current.token, 'open failed'));
    if (next == null) return;
    emit(EngineAdvanced(next.token));
    if (next.remote && !await _opens(next)) {
      emit(EngineFailed(next.token, 'open failed'));
    }
  }
}

void main() {
  final id = testInstallId();
  late Harness h;
  late FakePluginRunner runner;
  late OnlineRemotePlayback impl;

  Future<void> start(RunOutcome outcome) async {
    runner = FakePluginRunner()..answer(id, 'stream', outcome);
    final late = _LatePort();
    h = await Harness.create(
      tracks: 0,
      remoteTracks: 200,
      installId: id,
      remote: late,
      prepare: (h) async {
        final rows = PluginRows(h.db);
        await installStreaming(rows, installId: id);
        impl = OnlineRemotePlayback(
          rows: rows,
          runs: StreamingRunClient(runner, run: <R>(f) async => f()),
          http: proxyTestClient(() => 1).client,
          lockedIds: () async => {},
          limits: implLimits,
        );
        late.target = impl;
        h.engine = _PortEngine(impl);
      },
    );
    addTearDown(() async {
      await impl.close();
      await h.close();
    });
    await h.play();
    await h.settle();
    await h.settle();
  }

  void expectOnePause<T extends PlaybackNotice>() {
    expect(h.notices, hasLength(1));
    expect(h.notices.single, isA<T>());
    expect(h.c.queueState.current, 0);
    expect(h.c.intent, PlayIntent.paused);
    expect(h.notices.whereType<TrackSkipped>(), isEmpty);
    expect(h.notices.whereType<TrackFailed>(), isEmpty);
    expect(runner.calls.length, inInclusiveRange(1, 2));
  }

  /// No entry was marked bad: Play tries the same entry again instead of
  /// skipping it.
  Future<void> expectNothingMarkedBad() async {
    final loads = h.engine.remoteLoads;
    await h.c.play();
    await h.settle();
    await h.settle();
    expect(h.engine.remoteLoads, loads + 1);
    expect(h.c.queueState.current, 0);
  }

  test('200 entries, the network is off: one offline pause', () async {
    await start(
      const RunFailed(
        RunFailReason.timeout,
        fetchFailure: FetchFailureInfo(kind: FetchFailureKind.network),
      ),
    );
    expectOnePause<PausedOffline>();
    await expectNothingMarkedBad();
  });

  test('200 entries, the plugin is paused: one source pause', () async {
    await start(RunPaused(DateTime.now().add(const Duration(minutes: 10))));
    // The pause lifts only by the clock, so Play does not retry here.
    expectOnePause<PausedRateLimited>();
  });

  test('200 entries, the run is cancelled: one source pause', () async {
    await start(const RunCancelled(RunCancelReason.pluginChanged));
    expectOnePause<PausedSourceBusy>();
    await expectNothingMarkedBad();
  });

  test('an upstream name that does not resolve is offline, not busy', () async {
    final rig = await ImplRig.start();
    addTearDown(rig.close);
    rig.w.scriptStream(url: 'https://missing.example.test/a.mp3');
    final u = await rig.url();
    expect(await rig.open(u), isNull);
    expect((await rig.port.failureOf(u))?.kind, RemoteFailureKind.offline);
  });
}
