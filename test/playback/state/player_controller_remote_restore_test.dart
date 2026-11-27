import 'package:flutter_test/flutter_test.dart';
import 'package:kanaru/src/playback/data/queue_repository.dart';
import 'package:kanaru/src/playback/domain/audio_engine.dart';
import 'package:kanaru/src/playback/domain/play_intent.dart';

import '../support/controller_harness.dart';
import '../support/fake_remote_playback.dart';

/// Saves the queue of all tracks with entry [current] at [positionMs].
Future<void> _saveSession(
  Harness h, {
  int current = 0,
  int positionMs = 93000,
}) async {
  final items = await QueueRepository(h.db).replace(h.tracks, 1000);
  await h.settings.write(
    'playback.queue.current_entry',
    items[current].entryId,
  );
  await h.settings.write('playback.position_ms', positionMs);
  await h.settings.write('playback.context', {
    'kind': 'album',
    'ref': 'k',
    'label': 'Album',
  });
}

Future<void> _settle(Harness h) async {
  await h.settle();
  await h.settle();
}

void main() {
  group('restore', () {
    test('a remote current stays unopened until Play', () async {
      final port = FakeRemotePlayback();
      final h = await Harness.create(
        tracks: 0,
        remoteTracks: 3,
        remote: port,
        prepare: _saveSession,
      );
      addTearDown(h.close);
      await _settle(h);

      expect(h.engineCreations, 0);
      expect(h.engine.loads, isEmpty);
      expect(port.openOptionsCalls, 0);
      expect(port.prepareCalls, 0);
      expect(h.c.intent, PlayIntent.paused);
      final pos = await h.c.position.first;
      expect(pos.position, const Duration(seconds: 93));
      expect(pos.duration, const Duration(milliseconds: 200000));

      await h.c.play();
      await _settle(h);
      expect(h.engine.loads.single.remote, isTrue);
      expect(h.engine.lastStart, const Duration(seconds: 93));
      expect(h.engine.lastLoadPlay, isTrue);
    });

    test('a restored remote current is not opened by a drain', () async {
      final port = FakeRemotePlayback();
      final h = await Harness.create(
        tracks: 0,
        remoteTracks: 2,
        remote: port,
        prepare: _saveSession,
      );
      addTearDown(h.close);
      await _settle(h);
      await h.c.pause();
      await _settle(h);
      expect(h.engine.commands, isEmpty);
      expect(h.engine.remoteNexts, 0);
      expect(port.openOptionsCalls, 0);
    });
  });

  group('open rule', () {
    test(
      'paused browsing onto a remote entry loads nothing until Play',
      () async {
        final port = FakeRemotePlayback();
        final h = await Harness.create(
          tracks: 0,
          remoteTracks: 3,
          remote: port,
        );
        addTearDown(h.close);
        await h.play();
        await _settle(h);
        expect(h.engine.remoteLoads, 1);
        h.engine.emit(
          EngineLoaded(h.loadedToken, const Duration(seconds: 200)),
        );
        await _settle(h);
        await h.c.pause();
        await _settle(h);

        await h.c.next();
        await _settle(h);
        expect(h.c.queueState.current, 1);
        expect(h.engine.remoteLoads, 1, reason: 'paused browse opens nothing');
        expect(h.engine.commands.last, 'stop');
        final pos = await h.c.position.first;
        expect(pos.duration, const Duration(milliseconds: 200000));

        await h.c.play();
        await _settle(h);
        expect(h.engine.remoteLoads, 2);
        expect(
          h.engine.loads.last.token.entryId,
          h.c.queueState.currentItem!.entryId,
        );
      },
    );

    test('pausing a loaded remote entry still pauses the engine', () async {
      final port = FakeRemotePlayback();
      final h = await Harness.create(tracks: 0, remoteTracks: 2, remote: port);
      addTearDown(h.close);
      await h.play();
      await _settle(h);
      h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
      await _settle(h);
      await h.c.pause();
      await _settle(h);
      expect(h.engine.commands.last, 'pause');
      expect(h.engine.remoteLoads, 1);
    });

    test('remote current, local next: gapless hand-over and advance', () async {
      final port = FakeRemotePlayback();
      final h = await Harness.create(tracks: 1, remoteTracks: 1, remote: port);
      addTearDown(h.close);
      await h.play();
      await _settle(h);

      final first = h.engine.loads.single;
      expect(first.remote, isTrue);
      expect(first.path, h.remoteUri(0).toString());
      final next = h.engine.nexts.last!;
      expect(next.remote, isFalse);
      expect(next.path, '/music/t0.mp3');

      h.engine.emit(EngineLoaded(first.token, const Duration(seconds: 200)));
      h.engine.emit(EngineAdvanced(next.token));
      await _settle(h);
      expect(h.c.queueState.current, 1);
      expect(h.engine.loads, hasLength(1), reason: 'no reload on the advance');
    });
  });
}
