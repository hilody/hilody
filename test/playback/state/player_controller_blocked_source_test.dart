import 'package:hilody/src/database/tables.dart';
import 'package:hilody/src/extension/domain/cloud_source_block.dart';
import 'package:hilody/src/media/domain/track_id.dart';
import 'package:hilody/src/playback/data/playable_resolver.dart';
import 'package:hilody/src/playback/data/queue_repository.dart';
import 'package:hilody/src/playback/domain/audio_engine.dart';
import 'package:hilody/src/playback/domain/playable.dart';
import 'package:hilody/src/playback/domain/playback_notice.dart';
import 'package:hilody/src/playback/domain/remote_origin.dart';
import 'package:hilody/src/playback/domain/remote_playback.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../database/support/test_db.dart';
import '../support/controller_harness.dart';

class _CountingCloudPort extends NoRemotePlayback {
  var calls = 0;
  RemoteFailure? failure;

  @override
  Future<RemoteFailure?> failureOf(Uri uri) async => failure;

  @override
  Future<Playable> urlFor(RemoteTrackRef ref) async {
    calls++;
    final origin = ref.origin as CloudOrigin;
    return RemoteStream(
      Uri.parse(
        'http://127.0.0.1:1/tok/source-cloud/${origin.sourceUid}/${ref.locator}',
      ),
      ref.durationMs,
      origin: origin,
      sourceName: 'Cloud',
    );
  }
}

/// Two files in `h.tracks` and [songs] songs of one cloud source of [kind].
class _Setup {
  final port = _CountingCloudPort();
  final cloud = <TrackId>[];
  CloudSourceBlock? block;
  late Harness h;

  Future<void> create({
    String kind = 'third-cloud',
    int songs = 2,
    Future<void> Function()? prepare,
  }) async {
    h = await Harness.create(
      tracks: 2,
      remote: port,
      prepare: (created) async {
        h = created;
        final source = await addSource(
          h.db,
          kind: kind,
          name: 'Cloud',
          root: 'https://c.example',
        );
        await addMount(h.db, source, root: 'https://c.example');
        for (var i = 0; i < songs; i++) {
          cloud.add(
            TrackId(
              await addTrack(
                h.db,
                source,
                locator: 's$i',
                title: 'S$i',
                status: TrackStatus.remote,
              ),
            ),
          );
        }
        await prepare?.call();
      },
      wrapResolver: (_) =>
          LocalPlayableResolver(h.db, remote: port, blockOf: (_) => block),
    );
    addTearDown(h.close);
  }

  Future<void> loaded() async {
    h.engine.emit(EngineLoaded(h.loadedToken, const Duration(seconds: 200)));
    await h.settle();
  }

  /// Plays [cloud, cloud, file] with the first song loaded.
  Future<void> playTwoSongs() async {
    await h.c.playTracks([...cloud, h.tracks[0]], context: ctx);
    await h.settle();
    await loaded();
    expect(h.engine.nexts.last!.token.entryId, entry(1));
  }

  int entry(int i) => h.c.queueState.items[i].entryId;

  List<TrackSkipped> get skips => h.notices.whereType<TrackSkipped>().toList();
}

void main() {
  test('a song of an unknown kind is passed over and kept', () async {
    final s = _Setup()..block = CloudSourceBlock.notRegistered;
    await s.create(kind: 'telegram', songs: 1);
    final h = s.h;
    await h.c.playTracks([h.tracks[0], s.cloud[0], h.tracks[1]], context: ctx);
    await h.settle();
    await s.loaded();
    expect(h.engine.nexts.last!.path, '/music/t1.mp3');

    h.engine.emit(EngineAdvanced(h.engine.nexts.last!.token));
    await h.settle();
    expect(h.c.queueState.current, 2);
    final skip = s.skips.single;
    expect(
      (skip.reason, skip.count),
      (UnplayableReason.sourceNotRegistered, 1),
    );
    expect(s.port.calls, 0);
    expect(h.c.queueState.items[1].trackId, s.cloud[0]);
    final rows = await h.db.select(h.db.tracks).get();
    expect(rows.map((r) => r.id), contains(s.cloud[0].value));
  });

  test('a song that plays goes on after a pause once blocked', () async {
    final s = _Setup();
    await s.create();
    final h = s.h;
    await s.playTwoSongs();
    final loads = h.engine.loads.length;

    s.block = CloudSourceBlock.locked;
    await h.c.pause();
    await h.settle();
    await h.c.play();
    await h.settle();

    expect(h.engine.loads.length, loads);
    expect(h.c.queueState.current, 0);
    expect(s.skips, isEmpty);
    expect(h.engine.nexts.last!.path, '/music/t0.mp3');
  });

  test('the next song, already handed over, does not play', () async {
    final s = _Setup();
    await s.create();
    final h = s.h;
    await s.playTwoSongs();
    final next = h.engine.nexts.last!.token;

    s.block = CloudSourceBlock.locked;
    h.engine.emit(EngineAdvanced(next));
    await h.settle();

    expect(h.c.queueState.current, 2);
    expect(h.engine.loads.last.path, '/music/t0.mp3');
    expect(s.skips, hasLength(1));
  });

  test('nor when the engine reports it loaded at once', () async {
    final s = _Setup();
    await s.create();
    final h = s.h;
    await s.playTwoSongs();
    final next = h.engine.nexts.last!.token;

    s.block = CloudSourceBlock.locked;
    // One snapshot of the engine can carry both.
    h.engine.emit(EngineAdvanced(next));
    h.engine.emit(EngineLoaded(next, const Duration(seconds: 200)));
    await h.settle();

    expect(h.c.queueState.current, 2);
    expect(h.engine.loads.last.path, '/music/t0.mp3');
    expect(s.skips, hasLength(1));
  });

  test('a stream that breaks once blocked is not loaded again', () async {
    final s = _Setup();
    await s.create();
    final h = s.h;
    await s.playTwoSongs();
    final loads = h.engine.loads.length;

    s.block = CloudSourceBlock.locked;
    s.port.failure = const RemoteFailure(
      RemoteFailureKind.sourceRemoved,
      origin: CloudOrigin('x'),
      sourceName: 'Cloud',
    );
    h.engine.emit(EngineFailed(h.loadedToken, 'x'));
    await h.settle();

    expect(h.engine.loads.skip(loads).map((l) => l.path), ['/music/t0.mp3']);
    expect(h.c.queueState.current, 2);
  });

  for (final usableAgain in [false, true]) {
    test('a restored blocked song stays until Play '
        '(usable again: $usableAgain)', () async {
      final s = _Setup()..block = CloudSourceBlock.locked;
      await s.create(
        songs: 1,
        prepare: () async {
          final items = await QueueRepository(s.h.db)
              .replace([s.cloud[0], s.h.tracks[0]], 1000);
          await s.h.settings.write(
            'playback.queue.current_entry',
            items.first.entryId,
          );
        },
      );
      final h = s.h;
      await h.settle();
      expect(h.c.queueState.current, 0);
      expect(h.engine.loads, isEmpty);
      expect(h.notices, isEmpty);

      if (usableAgain) s.block = null;
      await h.c.play();
      await h.settle();
      expect(h.c.queueState.current, 0);
      expect(s.skips, isEmpty);
      if (usableAgain) {
        expect(h.engine.loads.single.token.entryId, s.entry(0));
        expect(h.notices, isEmpty);
      } else {
        // Play asked for this very song: it stays, with the reason.
        expect(h.engine.loads, isEmpty);
        expect(h.notices.single, isA<StoppedAtFailure>());
      }
    });
  }
}
