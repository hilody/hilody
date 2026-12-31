import 'package:flutter_test/flutter_test.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/play_intent.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';

import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

const _at = Duration(seconds: 60);
const _length = Duration(seconds: 200);

RemoteFailure _failure(RemoteFailureKind kind) =>
    RemoteFailure(kind, installId: 'inst-1', sourceName: 'Zing');

void main() {
  late FakeRemotePlayback port;
  late Harness h;

  setUp(() async {
    port = FakeRemotePlayback();
    h = await Harness.create(
      tracks: 0,
      remoteTracks: 4,
      remote: port,
      remoteDurationMs: _length.inMilliseconds,
    );
    addTearDown(h.close);
  });

  Future<void> settle() async {
    await h.settle();
    await h.settle();
  }

  Future<void> emit(EngineEvent event) async {
    h.engine.emit(event);
    await settle();
  }

  Future<EngineToken> start() async {
    await h.play();
    await settle();
    return h.loadedToken;
  }

  /// The first entry, opened and heard up to [_at].
  Future<EngineToken> playing() async {
    final token = await start();
    await emit(EngineLoaded(token, _length));
    h.engine.tickPosition(_at);
    await settle();
    return token;
  }

  test('a copy that does not open loads again, and only once', () async {
    final first = await start();
    port.badCopies.add(h.remoteUri(0));
    await emit(EngineFailed(first, 'gone'));

    expect(h.engine.loads, hasLength(2));
    expect(h.loadedToken.entryId, first.entryId);
    expect(h.c.intent, PlayIntent.playing);
    expect(h.notices, isEmpty);

    await emit(EngineFailed(h.loadedToken, 'gone'));
    expect(h.notices.whereType<StoppedAtFailure>(), hasLength(1));
  });

  test('a refusal of the engine itself keeps the copy', () async {
    final first = await start();
    port.badCopies.add(h.remoteUri(0));
    await emit(EngineFailed(first, 'refused', code: 'options-not-applied'));

    expect(port.dropped, isEmpty);
  });

  test('a cut goes on where it was heard and counts for nothing', () async {
    await playing();
    port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
    // As many as would pause the source, were they counted.
    for (var i = 0; i < 3; i++) {
      port.badCopies.add(h.remoteUri(0));
      await emit(EngineEnded(h.loadedToken));
      expect(h.engine.loads, hasLength(i + 2));
      expect(h.engine.lastStart, _at);
      await emit(EngineLoaded(h.loadedToken, _length));
    }
    expect(h.c.queueState.current, 0);
    expect(h.c.intent, PlayIntent.playing);
    expect(h.notices, isEmpty);
  });

  test('a next copy that does not open after the song ended loads again, not '
      'skipped', () async {
    final token = await start();
    await emit(EngineLoaded(token, _length));
    final next = h.engine.nexts.last!.token;
    port.badCopies.add(h.remoteUri(1));
    await emit(EngineFailed(next, 'gone'));

    expect(h.c.queueState.current, 1);
    expect(h.loadedToken.entryId, next.entryId);
    expect(h.engine.loads, hasLength(2));
    expect(h.notices, isEmpty);
  });

  test('a next copy that does not open while the song is cut: the song goes on '
      'first', () async {
    final token = await playing();
    port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
    port.badCopies.addAll([h.remoteUri(0), h.remoteUri(1)]);
    await emit(EngineFailed(h.engine.nexts.last!.token, 'gone'));

    expect(port.dropped, [h.remoteUri(1), h.remoteUri(0)]);
    expect(h.c.queueState.current, 0);
    expect(h.loadedToken.entryId, token.entryId);
    expect(h.engine.lastStart, _at);
    expect(h.notices, isEmpty);
  });

  test('a cut found after the engine moved on goes back to the song', () async {
    final token = await playing();
    port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
    port.badCopies.add(h.remoteUri(0));
    await emit(EngineAdvanced(h.engine.nexts.last!.token));

    expect(h.c.queueState.current, 0);
    expect(h.loadedToken.entryId, token.entryId);
    expect(h.engine.lastStart, _at);
    expect(h.notices, isEmpty);
  });

  // Half of the song counts as a listen.
  for (final (cut, end) in [(90, 180), (100, 200)]) {
    test('a reload at $cut s stays one listen up to $end s', () async {
      final token = await start();
      await emit(EngineLoaded(token, _length));
      Future<void> hear(int from, int to) async {
        for (var s = from + 5; s <= to; s += 5) {
          h.mono += const Duration(seconds: 5);
          h.engine.tickPosition(Duration(seconds: s));
          await settle();
        }
      }

      await hear(0, cut);
      port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
      port.badCopies.add(h.remoteUri(0));
      await emit(EngineEnded(h.loadedToken));
      await emit(EngineLoaded(h.loadedToken, _length));
      await hear(cut, end);

      await h.c.flushListens();
      final rows = await h.db
          .customSelect('SELECT listened_ms FROM play_log')
          .get();
      expect([for (final r in rows) r.read<int>('listened_ms')], [end * 1000]);
    });
  }

  test('without a network the reload pauses there and stops', () async {
    await playing();
    port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.track);
    port.badCopies.add(h.remoteUri(0));
    await emit(EngineEnded(h.loadedToken));
    port.failures[h.remoteUri(0)] = _failure(RemoteFailureKind.offline);
    await emit(EngineFailed(h.loadedToken, 'gone'));

    expect(h.notices.single, isA<PausedOffline>());
    expect(h.c.intent, PlayIntent.paused);
    expect(h.c.queueState.current, 0);
    expect(h.engine.loads, hasLength(2));
  });
}
